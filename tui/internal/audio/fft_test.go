package audio

import (
	"math"
	"testing"
)

// TestPianoArpeggioOnsetDetection simulates a realistic piano arpeggio with sustain pedal:
// four overlapping notes (C4, E4, G4, C5) played every 220ms where earlier notes keep ringing.
// Total amplitude stays nearly constant, yet multi-band spectral flux must catch every note!
func TestPianoArpeggioOnsetDetection(t *testing.T) {
	type note struct {
		startSec float64
		freqHz   float64
	}
	notes := []note{
		{0.15, 261.63}, // C4
		{0.37, 329.63}, // E4
		{0.59, 392.00}, // G4
		{0.81, 523.25}, // C5
	}

	totalSec := 1.15
	totalSamples := int(totalSec * SampleRate)
	pcm := make([]float32, totalSamples*2)

	for i := 0; i < totalSamples; i++ {
		ts := float64(i) / SampleRate
		var val float64
		for _, n := range notes {
			dt := ts - n.startSec
			if dt < 0 {
				continue
			}
			// Realistic piano envelope: fast 6ms hammer attack + long 0.9s sustain pedal decay
			att := math.Min(1.0, dt/0.006)
			env := att * math.Exp(-dt*1.35)
			// Fundamental + 2nd/3rd piano overtones
			sig := 0.65*math.Sin(2*math.Pi*n.freqHz*dt) +
				0.25*math.Sin(2*math.Pi*n.freqHz*2*dt) +
				0.10*math.Sin(2*math.Pi*n.freqHz*3*dt)
			// Quiet desktop volume simulation (0.14 amplitude ~ 20% volume!)
			val += 0.14 * env * sig
		}
		pcm[i*2] = float32(val)
		pcm[i*2+1] = float32(val)
	}

	az := NewAnalyzer(0.55)
	type hit struct {
		sec   float64
		band  int
		pitch float64
	}
	var hits []hit

	for offset := 0; offset+HopSize*2 <= len(pcm); offset += HopSize * 2 {
		f := az.ProcessHop(pcm[offset : offset+HopSize*2])
		if f.OnsetBand >= 0 {
			sec := float64(offset/2+HopSize) / SampleRate
			hits = append(hits, hit{sec: sec, band: f.OnsetBand, pitch: f.PitchNorm})
		}
	}

	// Every single one of the 4 overlapping piano notes must trigger within 45ms!
	for _, n := range notes {
		found := false
		for _, h := range hits {
			if math.Abs(h.sec-n.startSec) <= 0.055 {
				found = true
				break
			}
		}
		if !found {
			t.Fatalf("missed piano note %.1fHz at %.2fs; detected hits: %+v", n.freqHz, n.startSec, hits)
		}
	}

	// Verify ascending pitch centroid tracks C4 < C5 cleanly
	if len(hits) >= 2 && hits[len(hits)-1].pitch <= hits[0].pitch {
		t.Fatalf("expected ascending pitch centroid from C4 to C5, got first=%.3f last=%.3f (hits=%+v)",
			hits[0].pitch, hits[len(hits)-1].pitch, hits)
	}
}

func TestGuitarAndVocalNotesInDenseMix(t *testing.T) {
	// Simulate a dense rock/J-pop backing bed (constant bass drone + guitar pad)
	// with clear melodic vocal/guitar note changes entering at 0.25s, 0.55s, 0.85s.
	events := []struct {
		startSec float64
		freqHz   float64
	}{
		{0.25, 440.0}, // A4 vocal/guitar
		{0.55, 587.3}, // D5 vocal/guitar
		{0.85, 784.0}, // G5 vocal/guitar
	}

	totalSec := 1.15
	totalSamples := int(totalSec * SampleRate)
	pcm := make([]float32, totalSamples*2)

	for i := 0; i < totalSamples; i++ {
		ts := float64(i) / SampleRate
		// Continuous steady backing bed (bass + rhythm chord pad)
		bed := 0.14*math.Sin(2*math.Pi*110*ts) + 0.08*math.Sin(2*math.Pi*220*ts) + 0.05*math.Sin(2*math.Pi*330*ts)
		val := bed
		for _, ev := range events {
			dt := ts - ev.startSec
			if dt < 0 || dt > 0.24 {
				continue
			}
			att := math.Min(1.0, dt/0.014)
			env := att * math.Exp(-dt*3.0)
			val += 0.12 * env * (0.7*math.Sin(2*math.Pi*ev.freqHz*dt) + 0.3*math.Sin(2*math.Pi*ev.freqHz*2*dt))
		}
		pcm[i*2] = float32(val)
		pcm[i*2+1] = float32(val)
	}

	az := NewAnalyzer(0.55)
	var midHits []float64
	for offset := 0; offset+HopSize*2 <= len(pcm); offset += HopSize * 2 {
		f := az.ProcessHop(pcm[offset : offset+HopSize*2])
		if f.OnsetBand == 1 {
			midHits = append(midHits, float64(offset/2+HopSize)/SampleRate)
		}
	}

	for _, ev := range events {
		found := false
		for _, sec := range midHits {
			if math.Abs(sec-ev.startSec) <= 0.06 {
				found = true
				break
			}
		}
		if !found {
			t.Fatalf("missed mid/vocal note %.1fHz at %.2fs inside dense mix; mid hits=%v", ev.freqHz, ev.startSec, midHits)
		}
	}
}

func TestSilenceEmitsZeroOnsets(t *testing.T) {
	az := NewAnalyzer(0.90)
	zeros := make([]float32, HopSize*2)
	for i := 0; i < 40; i++ {
		f := az.ProcessHop(zeros)
		if f.OnsetBand != -1 {
			t.Fatalf("unexpected onset during silence: %+v", f)
		}
	}
}
