package wallpaper

import (
	"image"
	"image/color"
	"image/png"
	"os"
	"path/filepath"
	"testing"
)

func TestRenderFrostedPatch(t *testing.T) {
	dir := t.TempDir()
	wp := filepath.Join(dir, "teal_dark.png")

	img := image.NewRGBA(image.Rect(0, 0, 320, 180))
	for y := 0; y < 180; y++ {
		for x := 0; x < 320; x++ {
			img.SetRGBA(x, y, color.RGBA{R: 18, G: 78, B: 112, A: 255})
		}
	}
	f, err := os.Create(wp)
	if err != nil {
		t.Fatal(err)
	}
	if err := png.Encode(f, img); err != nil {
		t.Fatal(err)
	}
	_ = f.Close()

	outPath, err := RenderFrostedPatch(wp, 1920, 1080, 900, 360)
	if err != nil {
		t.Fatalf("RenderFrostedPatch failed: %v", err)
	}
	defer os.Remove(outPath)

	rf, err := os.Open(outPath)
	if err != nil {
		t.Fatalf("open frosted patch failed: %v", err)
	}
	defer rf.Close()
	decoded, err := png.Decode(rf)
	if err != nil {
		t.Fatalf("decode frosted patch failed: %v", err)
	}
	if decoded.Bounds().Dx() < 100 || decoded.Bounds().Dy() < 50 {
		t.Fatalf("unexpected frosted patch size: %v", decoded.Bounds())
	}
	// Verify dark teal was lifted into luminous frosted cyan-blue (not dark/black!)
	r16, g16, b16, a16 := decoded.At(decoded.Bounds().Dx()/2, decoded.Bounds().Dy()/2).RGBA()
	if a16 != 0xffff || (b16>>8) < 160 || (g16>>8) < 140 || (r16>>8) >= (b16>>8) {
		t.Fatalf("expected luminous frosted cyan-blue pixel, got rgba(%d,%d,%d,%d)", r16>>8, g16>>8, b16>>8, a16>>8)
	}
}
