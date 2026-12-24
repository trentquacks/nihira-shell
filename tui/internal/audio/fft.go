package audio

import (
	"bufio"
	"context"
	"encoding/binary"
	"fmt"
	"io"
	"math"
	"math/cmplx"
	"os"
	"os/exec"
	"syscall"
)

const (
	SampleRate = 44100
	FFTSize    = 1024
	HopSize    = 735 // ~16.67 ms = 60 Hz exact
	NumBins    = FFTSize / 2
	histLen    = 12 // ~200 ms local spectral-flux baseline window
)

// Frame holds one 60Hz real-time spectral analysis frame.
type Frame struct {
	Bass          float64 // 0..1 normalized low-end energy (43-215 Hz)
	Mid           float64 // 0..1 normalized piano/vocal/melody energy (258-1720 Hz)
	High          float64 // 0..1 normalized treble/sparkle energy (1765-7960 Hz)
	Balance       float64 // -1..1 stereo left/right energy balance
	OnsetBand     int     // -1 = none, 0 = bass, 1 = mid (piano/melody), 2 = high
	OnsetStrength float64 // 0..1 musical impact strength
	PitchNorm     float64 // 0..1 log-frequency pitch centroid of the note onset
}

// Analyzer performs low-latency multi-band log-spectral-flux onset detection
// and 3-band adaptive energy tracking on streaming mono/stereo PCM audio.
type Analyzer struct {
	sensitivity float64
	hann        [FFTSize]float64
	ring        [FFTSize]float64
	fftBuf      [FFTSize]complex128
	prevMag     [NumBins]float64
	hasPrev     bool

	agcRMS      float64
	bandCeil    [3]float64
	bandEnergy  [3]float64
	smoothBal   float64
	fluxHist    [3][histLen]float64
	fluxHistIdx int
	fluxHistCnt int
	fluxPrev    [3]float64
	fluxPrev2   [3]float64
	prevPitch   [3]float64
	cooldown    [3]int
}

func NewAnalyzer(sensitivity float64) *Analyzer {
	if sensitivity < 0.10 {
		sensitivity = 0.10
	}
	if sensitivity > 1.0 {
		sensitivity = 1.0
	}
	a := &Analyzer{
		sensitivity: sensitivity,
		hasPrev:     true,
		agcRMS:      0.04,
		bandCeil:    [3]float64{1.2, 1.0, 0.75},
	}
	for i := 0; i < FFTSize; i++ {
		a.hann[i] = 0.5 * (1.0 - math.Cos(2.0*math.Pi*float64(i)/float64(FFTSize-1)))
	}
	return a
}

// ProcessHop ingests exactly HopSize interleaved stereo float32 samples (left, right pairs)
// and returns the resulting 60Hz spectral frame.
func (a *Analyzer) ProcessHop(stereo []float32) Frame {
	frames := len(stereo) / 2
	if frames > HopSize {
		frames = HopSize
	}

	// Shift sliding 1024-sample window left by `frames`
	copy(a.ring[:FFTSize-frames], a.ring[frames:])

	var sumL2, sumR2, sumM2 float64
	for i := 0; i < frames; i++ {
		l := float64(stereo[i*2])
		r := float64(stereo[i*2+1])
		m := 0.5 * (l + r)
		a.ring[FFTSize-frames+i] = m
		sumL2 += l * l
		sumR2 += r * r
		sumM2 += m * m
	}

	rms := 0.0
	if frames > 0 {
		rms = math.Sqrt(sumM2 / float64(frames))
	}

	// Stereo energy balance (-1 left .. +1 right)
	if sumLR := sumL2 + sumR2; sumLR > 1e-8 {
		bal := (sumR2 - sumL2) / sumLR
		a.smoothBal = a.smoothBal*0.72 + bal*0.28
	} else {
		a.smoothBal *= 0.90
	}

	// Silence gate: decay energies smoothly, zero prev spectrum & push 0 into flux history
	if rms < 0.00045 {
		for b := 0; b < 3; b++ {
			a.bandEnergy[b] *= 0.82
			if a.cooldown[b] > 0 {
				a.cooldown[b]--
			}
			a.fluxHist[b][a.fluxHistIdx] = 0
			a.fluxPrev2[b] = a.fluxPrev[b]
			a.fluxPrev[b] = 0
		}
		a.fluxHistIdx = (a.fluxHistIdx + 1) % histLen
		if a.fluxHistCnt < histLen {
			a.fluxHistCnt++
		}
		a.prevMag = [NumBins]float64{}
		return Frame{
			Bass:      a.bandEnergy[0],
			Mid:       a.bandEnergy[1],
			High:      a.bandEnergy[2],
			Balance:   a.smoothBal,
			OnsetBand: -1,
		}
	}

	// Adaptive AGC normalizes 10% or 100% desktop volume cleanly before log-spectrum
	if rms > a.agcRMS {
		a.agcRMS = a.agcRMS*0.84 + rms*0.16
	} else {
		a.agcRMS = a.agcRMS*0.992 + rms*0.008
	}
	if a.agcRMS < 0.005 {
		a.agcRMS = 0.005
	}
	gain := 0.24 / a.agcRMS
	if gain > 28.0 {
		gain = 28.0
	}

	// Apply Hann window + radix-2 FFT
	for i := 0; i < FFTSize; i++ {
		a.fftBuf[i] = complex(a.ring[i]*a.hann[i]*gain, 0)
	}
	fftInPlace(a.fftBuf[:])

	// Log-compressed magnitudes & peak-weighted 3-band spectral flux.
	// Using RMS + peak bin diff (instead of plain bin-count average) ensures narrowband
	// melodic events like vocals, guitars, and piano notes trigger just as crisply as
	// broadband claps/snares even inside a dense rock/J-pop mix!
	// Bin spacing = 44100 / 1024 ≈ 43.07 Hz:
	//   Band 0 (Bass): 1..5    (43 - 215 Hz)   — kick, bass guitar, low piano
	//   Band 1 (Mid):  6..48   (258 - 2067 Hz) — vocals, electric guitar, piano melody
	//   Band 2 (High): 49..185 (2110 - 7967 Hz)— high piano, vocal air, claps/hats
	const normScale = 2.0 / float64(FFTSize)
	const logMin = 0.0  // log2(1)
	const logMax = 7.53 // log2(185)

	var bandMag [3]float64
	var bandSqFlux [3]float64
	var bandMaxDiff [3]float64
	var bandFlux [3]float64
	var bandPitchNum [3]float64
	var bandPitchDen [3]float64
	var bandCounts = [3]float64{5, 43, 137}

	var curMag [NumBins]float64
	for k := 1; k <= 185; k++ {
		raw := cmplx.Abs(a.fftBuf[k]) * normScale
		lm := math.Log1p(34.0 * raw)
		curMag[k] = lm

		var b int
		switch {
		case k <= 5:
			b = 0
		case k <= 48:
			b = 1
		default:
			b = 2
		}

		bandMag[b] += lm
		if a.hasPrev {
			diff := lm - a.prevMag[k]
			if diff > 0 {
				bandSqFlux[b] += diff * diff
				if diff > bandMaxDiff[b] {
					bandMaxDiff[b] = diff
				}
				w := diff * diff
				bandPitchNum[b] += (math.Log2(float64(k)) - logMin) / (logMax - logMin) * w
				bandPitchDen[b] += w
			}
		}
	}
	a.prevMag = curMag
	a.hasPrev = true

	// Normalize 3-band energies with per-band slow adaptive ceiling
	for b := 0; b < 3; b++ {
		avgM := bandMag[b] / bandCounts[b]
		if avgM > a.bandCeil[b] {
			a.bandCeil[b] = a.bandCeil[b]*0.78 + avgM*0.22
		} else {
			a.bandCeil[b] = math.Max(0.24, a.bandCeil[b]*0.996+avgM*0.004)
		}
		target := clamp01(avgM / a.bandCeil[b])
		if target > a.bandEnergy[b] {
			a.bandEnergy[b] = a.bandEnergy[b]*0.45 + target*0.55
		} else {
			a.bandEnergy[b] = a.bandEnergy[b]*0.86 + target*0.14
		}
		// Hybrid RMS + peak-bin flux: narrowband vocals/guitars/piano pop out cleanly!
		rmsFlux := math.Sqrt(bandSqFlux[b] / bandCounts[b])
		if b == 1 {
			// Vocal & guitar band favors strong tonal bin jumps (melody/chord changes)
			bandFlux[b] = rmsFlux*0.52 + bandMaxDiff[b]*0.48
		} else if b == 0 {
			bandFlux[b] = rmsFlux*0.65 + bandMaxDiff[b]*0.35
		} else {
			// High band leans slightly more on RMS so random tiny hiss doesn't overwhelm vocals
			bandFlux[b] = rmsFlux*0.72 + bandMaxDiff[b]*0.28
		}
	}

	// Update per-band rolling flux history and pick musical note onsets.
	// Calibrated so default sensitivity (0.38) feels calm, intentional, and musical
	// (~1.5-3 orbs/sec on full songs), while raising sensitivity catches delicate nuances.
	sens := a.sensitivity
	threshMul := [3]float64{
		2.12 - sens*0.72, // bass (kick & bassline)
		1.98 - sens*0.68, // mid (vocals, guitars & piano)
		2.28 - sens*0.72, // high (claps/cymbals — restrained so melodies lead)
	}
	absFloor := [3]float64{
		0.20 - sens*0.10,
		0.17 - sens*0.09,
		0.19 - sens*0.10,
	}
	minCooldown := [3]int{
		maxInt(6, int(math.Round(19-sens*11))), // bass ~245ms at 0.38
		maxInt(5, int(math.Round(16-sens*10))), // vocals/guitar/piano ~200ms at 0.38
		maxInt(6, int(math.Round(20-sens*11))), // high ~260ms at 0.38
	}

	bestBand := -1
	bestScore := 0.0
	bestStrength := 0.0
	bestPitch := 0.5

	for b := 0; b < 3; b++ {
		if a.cooldown[b] > 0 {
			a.cooldown[b]--
		}

		// Local mean flux over last ~200ms
		mean := 0.0
		if a.fluxHistCnt > 0 {
			for i := 0; i < a.fluxHistCnt; i++ {
				mean += a.fluxHist[b][i]
			}
			mean /= float64(a.fluxHistCnt)
		}

		// 1-frame local peak confirmation (16ms latency, zero double-triggers!)
		cand := a.fluxPrev[b]
		isPeak := cand > 0 && cand >= a.fluxPrev2[b] && cand > bandFlux[b]
		thresh := mean*threshMul[b] + absFloor[b]

		if isPeak && cand > thresh && a.cooldown[b] == 0 {
			ratio := cand / math.Max(0.02, thresh)
			str := clamp01(0.42 + (ratio-1.0)*0.52 + a.bandEnergy[b]*0.26)
			score := ratio
			if b == 1 {
				score *= 1.25 // prioritize vocals / guitar / piano clarity when coinciding with hats
			} else if b == 0 {
				score *= 1.10
			}
			if score > bestScore {
				bestScore = score
				bestBand = b
				bestStrength = str
				bestPitch = a.prevPitch[b]
			}
			a.cooldown[b] = minCooldown[b]
		}

		// Push the already-evaluated frame into ring history (never contaminating `cand` with itself)
		a.fluxHist[b][a.fluxHistIdx] = a.fluxPrev2[b]
		a.fluxPrev2[b] = a.fluxPrev[b]
		a.fluxPrev[b] = bandFlux[b]
		if bandPitchDen[b] > 1e-9 {
			a.prevPitch[b] = clamp01(bandPitchNum[b] / bandPitchDen[b])
		} else {
			a.prevPitch[b] = [3]float64{0.18, 0.52, 0.82}[b]
		}
	}

	a.fluxHistIdx = (a.fluxHistIdx + 1) % histLen
	if a.fluxHistCnt < histLen {
		a.fluxHistCnt++
	}

	return Frame{
		Bass:          a.bandEnergy[0],
		Mid:           a.bandEnergy[1],
		High:          a.bandEnergy[2],
		Balance:       a.smoothBal,
		OnsetBand:     bestBand,
		OnsetStrength: bestStrength,
		PitchNorm:     bestPitch,
	}
}

// StreamPipeWire captures the default PipeWire output monitor via parec (or pw-cat fallback)
// and streams 60Hz spectral frames to w until ctx is cancelled or stdout closes.
func StreamPipeWire(ctx context.Context, sensitivity float64, w io.Writer) error {
	var cmd *exec.Cmd
	if parecPath, err := exec.LookPath("parec"); err == nil {
		cmd = exec.CommandContext(ctx, parecPath,
			"-d", "@DEFAULT_MONITOR@",
			"--format=float32le",
			"--rate=44100",
			"--channels=2",
			"--latency-msec=16",
			"--process-time-msec=16",
			"--raw",
		)
	} else if pwCatPath, err := exec.LookPath("pw-cat"); err == nil {
		cmd = exec.CommandContext(ctx, pwCatPath,
			"--record",
			"--raw",
			"--format=f32",
			"--rate=44100",
			"--channels=2",
			"--latency=16ms",
			"-P", "stream.capture.sink=true",
			"-",
		)
	} else {
		return fmt.Errorf("neither parec nor pw-cat found in PATH")
	}

	// Ensure child capture daemon dies immediately if parent exits (zero zombie processes)
	cmd.SysProcAttr = &syscall.SysProcAttr{Pdeathsig: syscall.SIGTERM}
	cmd.Stderr = io.Discard

	stdout, err := cmd.StdoutPipe()
	if err != nil {
		return err
	}
	if err := cmd.Start(); err != nil {
		return err
	}
	defer func() {
		if cmd.Process != nil {
			_ = cmd.Process.Kill()
		}
		_ = cmd.Wait()
	}()

	analyzer := NewAnalyzer(sensitivity)
	rawBuf := make([]byte, HopSize*2*4) // 735 stereo float32 frames
	samples := make([]float32, HopSize*2)
	bw := bufio.NewWriterSize(w, 256)

	for {
		if _, err := io.ReadFull(stdout, rawBuf); err != nil {
			if err == io.EOF || err == io.ErrUnexpectedEOF || ctx.Err() != nil {
				return nil
			}
			return err
		}
		for i := range samples {
			bits := binary.LittleEndian.Uint32(rawBuf[i*4 : i*4+4])
			samples[i] = math.Float32frombits(bits)
		}
		f := analyzer.ProcessHop(samples)
		if _, err := fmt.Fprintf(bw, "%.3f %.3f %.3f %.3f %d %.3f %.3f\n",
			f.Bass, f.Mid, f.High, f.Balance, f.OnsetBand, f.OnsetStrength, f.PitchNorm); err != nil {
			return nil
		}
		if err := bw.Flush(); err != nil {
			return nil
		}
	}
}

// RunCLI runs StreamPipeWire writing to os.Stdout until terminated.
func RunCLI(ctx context.Context, sensitivity float64) error {
	return StreamPipeWire(ctx, sensitivity, os.Stdout)
}

// fftInPlace performs an iterative radix-2 Cooley-Tukey FFT on power-of-two slice x.
func fftInPlace(x []complex128) {
	n := len(x)
	// Bit-reversal permutation
	for i, j := 1, 0; i < n; i++ {
		bit := n >> 1
		for ; j&bit != 0; bit >>= 1 {
			j ^= bit
		}
		j ^= bit
		if i < j {
			x[i], x[j] = x[j], x[i]
		}
	}
	// Butterfly stages
	for size := 2; size <= n; size <<= 1 {
		half := size >> 1
		angle := -2.0 * math.Pi / float64(size)
		wStep := complex(math.Cos(angle), math.Sin(angle))
		for start := 0; start < n; start += size {
			w := complex(1, 0)
			for k := 0; k < half; k++ {
				u := x[start+k]
				v := w * x[start+k+half]
				x[start+k] = u + v
				x[start+k+half] = u - v
				w *= wStep
			}
		}
	}
}

func clamp01(v float64) float64 {
	if v < 0 {
		return 0
	}
	if v > 1 {
		return 1
	}
	return v
}

func maxInt(a, b int) int {
	if a > b {
		return a
	}
	return b
}
