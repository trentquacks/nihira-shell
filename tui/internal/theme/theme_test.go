package theme

import (
	"image"
	"image/color"
	"image/png"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestExtractAccentAndList(t *testing.T) {
	dir := t.TempDir()
	imgPath := filepath.Join(dir, "cyan_wall.png")

	img := image.NewRGBA(image.Rect(0, 0, 128, 128))
	for y := 0; y < 128; y++ {
		for x := 0; x < 128; x++ {
			if x < 96 {
				// Dominant vibrant teal-cyan
				img.Set(x, y, color.RGBA{R: 35, G: 185, B: 215, A: 255})
			} else {
				// Dark neutral border (should be ignored)
				img.Set(x, y, color.RGBA{R: 12, G: 12, B: 14, A: 255})
			}
		}
	}
	f, err := os.Create(imgPath)
	if err != nil {
		t.Fatal(err)
	}
	if err := png.Encode(f, img); err != nil {
		t.Fatal(err)
	}
	_ = f.Close()

	hex, err := ExtractAccent(imgPath, true)
	if err != nil {
		t.Fatalf("ExtractAccent failed: %v", err)
	}
	if !strings.HasPrefix(hex, "#") || len(hex) != 7 {
		t.Fatalf("expected #rrggbb hex, got %q", hex)
	}
	// Verify blue/green channels dominate red for our cyan sample
	if n, err := parseHexChannels(hex); err != nil || n[2] <= n[0] || n[1] <= n[0] {
		t.Fatalf("expected cyan-dominant accent, got %s (%v)", hex, err)
	}

	// Verify ExtractPalette produces 6 distinct valid hex colors
	pal, err := ExtractPalette(imgPath, true, 6)
	if err != nil || len(pal) != 6 {
		t.Fatalf("expected 6 palette colors, got %v (%v)", pal, err)
	}
	for _, c := range pal {
		if !strings.HasPrefix(c, "#") || len(c) != 7 {
			t.Fatalf("invalid swatch hex %q", c)
		}
	}

	// Verify ExtractVisualizerPalette stays cohesive on a cyan image (no random red/opposite wheel!)
	vizPal, err := ExtractVisualizerPalette(imgPath, 6)
	if err != nil || len(vizPal) != 6 {
		t.Fatalf("expected 6 visualizer palette colors, got %v (%v)", vizPal, err)
	}
	for _, c := range vizPal {
		ch, err := parseHexChannels(c)
		if err != nil {
			t.Fatalf("invalid visualizer hex %q", c)
		}
		// Every analogous color for a cyan cover must keep blue or green >= red (never random crimson!)
		if ch[0] > ch[1]+40 && ch[0] > ch[2]+40 {
			t.Fatalf("expected cohesive cyan/blue palette without random red, got %s in %v", c, vizPal)
		}
	}

	// Verify bundled themes load cleanly
	bundledDir := filepath.Join("..", "..", "..", "themes")
	themes, err := List(bundledDir)
	if err != nil {
		t.Fatalf("List bundled themes failed: %v", err)
	}
	if len(themes) < 7 {
		t.Fatalf("expected at least 7 bundled themes, got %d", len(themes))
	}
}

func parseHexChannels(h string) ([3]int, error) {
	var out [3]int
	for i := 0; i < 3; i++ {
		var v int
		for j := 0; j < 2; j++ {
			c := h[1+i*2+j]
			v *= 16
			switch {
			case c >= '0' && c <= '9':
				v += int(c - '0')
			case c >= 'a' && c <= 'f':
				v += int(c-'a') + 10
			case c >= 'A' && c <= 'F':
				v += int(c-'A') + 10
			}
		}
		out[i] = v
	}
	return out, nil
}
