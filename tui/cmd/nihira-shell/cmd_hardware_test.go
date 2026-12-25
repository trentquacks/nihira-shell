package main

import (
	"math"
	"os"
	"path/filepath"
	"testing"
)

func TestPickBacklightDirPriority(t *testing.T) {
	base := t.TempDir()

	mkDev := func(name, devType, maxB, curB string) string {
		d := filepath.Join(base, name)
		if err := os.MkdirAll(d, 0o755); err != nil {
			t.Fatal(err)
		}
		if devType != "" {
			_ = os.WriteFile(filepath.Join(d, "type"), []byte(devType+"\n"), 0o644)
		}
		if maxB != "" {
			_ = os.WriteFile(filepath.Join(d, "max_brightness"), []byte(maxB+"\n"), 0o644)
		}
		if curB != "" {
			_ = os.WriteFile(filepath.Join(d, "actual_brightness"), []byte(curB+"\n"), 0o644)
		}
		return d
	}

	mkDev("acpi_video0", "firmware", "100", "50")
	mkDev("broken_bl", "raw", "0", "0")
	rawDir := mkDev("amdgpu_bl1", "raw", "255", "128")

	got := pickBacklightDirFrom(base)
	if got != rawDir {
		t.Fatalf("expected raw backlight %q, got %q", rawDir, got)
	}

	ratio, ok := readBacklightRatio(got)
	if !ok {
		t.Fatalf("expected valid ratio from %q", got)
	}
	want := 128.0 / 255.0
	if math.Abs(ratio-want) > 0.001 {
		t.Fatalf("ratio mismatch: got %.4f, want %.4f", ratio, want)
	}
}

func TestReadBacklightRatioFallbackAndClamp(t *testing.T) {
	dir := t.TempDir()
	_ = os.WriteFile(filepath.Join(dir, "max_brightness"), []byte("100\n"), 0o644)
	_ = os.WriteFile(filepath.Join(dir, "brightness"), []byte("150\n"), 0o644)

	ratio, ok := readBacklightRatio(dir)
	if !ok || ratio != 1.0 {
		t.Fatalf("expected clamped ratio 1.0 from brightness fallback, got %.4f (ok=%v)", ratio, ok)
	}

	if _, ok := readBacklightRatio(""); ok {
		t.Fatal("expected empty dir to return ok=false")
	}
}
