package config

import (
	"os"
	"path/filepath"
	"testing"
)

func TestSaveLoadRoundTripAndNormalize(t *testing.T) {
	dir := t.TempDir()
	path := filepath.Join(dir, "config.json")

	cfg := Default()
	cfg.Appearance.Theme = "catppuccin-mocha"
	cfg.Appearance.SurfaceMode = "glass"
	cfg.Appearance.GlassOpacity = 0.72
	cfg.Appearance.DisplayFont = "SF Pro Display"
	cfg.Appearance.BodyFont = "SF Pro Text"
	cfg.Motion.Speed = 1.4
	cfg.Hooks.OnThemeChange = "~/bin/theme-ctl set-palette {id}"

	if err := SaveTo(path, cfg); err != nil {
		t.Fatalf("SaveTo failed: %v", err)
	}

	got, err := LoadFrom(path)
	if err != nil {
		t.Fatalf("LoadFrom failed: %v", err)
	}
	if got.Appearance.Theme != "catppuccin-mocha" {
		t.Fatalf("theme mismatch: got %q", got.Appearance.Theme)
	}
	if got.Appearance.SurfaceMode != "glass" {
		t.Fatalf("surfaceMode mismatch: got %q", got.Appearance.SurfaceMode)
	}
	if got.Appearance.DisplayFont != "SF Pro Display" || got.Appearance.BodyFont != "SF Pro Text" {
		t.Fatalf("font mismatch: %+v", got.Appearance)
	}
	if got.Hooks.OnThemeChange != "~/bin/theme-ctl set-palette {id}" {
		t.Fatalf("hook mismatch: %q", got.Hooks.OnThemeChange)
	}

	// Verify partial JSON merges onto defaults cleanly
	partialPath := filepath.Join(dir, "partial.json")
	if err := os.WriteFile(partialPath, []byte(`{"appearance":{"surfaceMode":"invalid","fontSize":99}}`), 0o644); err != nil {
		t.Fatal(err)
	}
	merged, err := LoadFrom(partialPath)
	if err != nil {
		t.Fatalf("LoadFrom partial failed: %v", err)
	}
	if merged.Appearance.SurfaceMode != "solid" {
		t.Fatalf("expected invalid surfaceMode clamped to solid, got %q", merged.Appearance.SurfaceMode)
	}
	if merged.Appearance.FontSize != 22 {
		t.Fatalf("expected fontSize clamped to 22, got %d", merged.Appearance.FontSize)
	}
	if merged.Appearance.DisplayFont != "SF Pro Rounded" {
		t.Fatalf("expected missing DisplayFont default preserved, got %q", merged.Appearance.DisplayFont)
	}
	if merged.Media.HoverVisualizer != "waves" {
		t.Fatalf("expected default HoverVisualizer waves, got %q", merged.Media.HoverVisualizer)
	}

	// Verify legacy hoverWaves:false migrates cleanly to hoverVisualizer:"off"
	legacyPath := filepath.Join(dir, "legacy.json")
	if err := os.WriteFile(legacyPath, []byte(`{"media":{"hoverWaves":false}}`), 0o644); err != nil {
		t.Fatal(err)
	}
	legacy, err := LoadFrom(legacyPath)
	if err != nil {
		t.Fatalf("LoadFrom legacy failed: %v", err)
	}
	if legacy.Media.HoverVisualizer != "off" {
		t.Fatalf("expected legacy hoverWaves:false to migrate to off, got %q", legacy.Media.HoverVisualizer)
	}
}
