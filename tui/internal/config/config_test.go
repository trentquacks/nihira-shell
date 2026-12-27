package config

import (
	"os"
	"path/filepath"
	"strings"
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
	cfg.Hooks.OnThemeChange = "~/bin/my-theme-hook {id}"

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
	if got.Hooks.OnThemeChange != "~/bin/my-theme-hook {id}" {
		t.Fatalf("hook mismatch: %q", got.Hooks.OnThemeChange)
	}
	if got.Island.AutoHide || got.Island.AutoHideDelayMs != 0 {
		t.Fatalf("expected AutoHide defaults (false, 0), got (%v, %d)", got.Island.AutoHide, got.Island.AutoHideDelayMs)
	}

	// Verify autoHide & autoHideDelayMs round-trip and clamping
	autoHidePath := filepath.Join(dir, "autohide.json")
	cfg.Island.AutoHide = true
	cfg.Island.AutoHideDelayMs = 1250
	if err := SaveTo(autoHidePath, cfg); err != nil {
		t.Fatalf("SaveTo autohide failed: %v", err)
	}
	gotAH, err := LoadFrom(autoHidePath)
	if err != nil {
		t.Fatalf("LoadFrom autohide failed: %v", err)
	}
	if !gotAH.Island.AutoHide || gotAH.Island.AutoHideDelayMs != 1250 {
		t.Fatalf("expected autoHide=true delay=1250, got (%v, %d)", gotAH.Island.AutoHide, gotAH.Island.AutoHideDelayMs)
	}

	clampAHPath := filepath.Join(dir, "autohide_clamp.json")
	if err := os.WriteFile(clampAHPath, []byte(`{"island":{"autoHide":true,"autoHideDelayMs":99999}}`), 0o644); err != nil {
		t.Fatal(err)
	}
	clampedAH, err := LoadFrom(clampAHPath)
	if err != nil {
		t.Fatalf("LoadFrom autohide_clamp failed: %v", err)
	}
	if !clampedAH.Island.AutoHide || clampedAH.Island.AutoHideDelayMs != 5000 {
		t.Fatalf("expected autoHideDelayMs clamped to 5000, got (%v, %d)", clampedAH.Island.AutoHide, clampedAH.Island.AutoHideDelayMs)
	}

	negAHPath := filepath.Join(dir, "autohide_neg.json")
	if err := os.WriteFile(negAHPath, []byte(`{"island":{"autoHideDelayMs":-200}}`), 0o644); err != nil {
		t.Fatal(err)
	}
	negAH, err := LoadFrom(negAHPath)
	if err != nil {
		t.Fatalf("LoadFrom autohide_neg failed: %v", err)
	}
	if negAH.Island.AutoHide || negAH.Island.AutoHideDelayMs != 0 {
		t.Fatalf("expected negative autoHideDelayMs clamped to 0 and default autoHide=false, got (%v, %d)", negAH.Island.AutoHide, negAH.Island.AutoHideDelayMs)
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

	// Verify legacy removed tokens (spacingUnit, radiusSmall, clipboardBackend) load cleanly and are omitted on save
	deadTokensPath := filepath.Join(dir, "legacy_tokens.json")
	if err := os.WriteFile(deadTokensPath, []byte(`{"appearance":{"fontSize":15,"spacingUnit":6,"radiusSmall":8,"radiusMedium":18},"launcher":{"clipboardBackend":"clipse"}}`), 0o644); err != nil {
		t.Fatal(err)
	}
	loadedLegacy, err := LoadFrom(deadTokensPath)
	if err != nil {
		t.Fatalf("LoadFrom legacy_tokens failed: %v", err)
	}
	if loadedLegacy.Appearance.FontSize != 15 || loadedLegacy.Appearance.RadiusMedium != 18 {
		t.Fatalf("unexpected legacy token load result: %+v", loadedLegacy.Appearance)
	}
	if loadedLegacy.Launcher.ClipboardMaxItems != 100 {
		t.Fatalf("expected default ClipboardMaxItems=100, got %d", loadedLegacy.Launcher.ClipboardMaxItems)
	}
	resavedPath := filepath.Join(dir, "resaved.json")
	if err := SaveTo(resavedPath, loadedLegacy); err != nil {
		t.Fatalf("SaveTo resaved failed: %v", err)
	}
	rawResaved, err := os.ReadFile(resavedPath)
	if err != nil {
		t.Fatal(err)
	}
	for _, dead := range []string{`"spacingUnit"`, `"radiusSmall"`, `"clipboardBackend"`} {
		if strings.Contains(string(rawResaved), dead) {
			t.Fatalf("expected %s omitted from saved config, got:\n%s", dead, string(rawResaved))
		}
	}
}

func TestStateRoundTripPreservesAppFrecency(t *testing.T) {
	dir := t.TempDir()
	path := filepath.Join(dir, "state.json")

	// Simulate QML writing appFrecency alongside wallpaper/accent state
	seed := `{"dnd":false,"nightLight":true,"extractedAccent":"#82aaff","lastWallpapers":{"_current":"/tmp/wp.jpg"},"appFrecency":{"Firefox":9,"Kitty":4}}`
	if err := os.WriteFile(path, []byte(seed), 0o644); err != nil {
		t.Fatal(err)
	}

	st, err := LoadStateFrom(path)
	if err != nil {
		t.Fatalf("LoadStateFrom failed: %v", err)
	}
	if st.AppFrecency["Firefox"] != 9 || st.AppFrecency["Kitty"] != 4 {
		t.Fatalf("expected appFrecency preserved on load, got %+v", st.AppFrecency)
	}

	// Simulate theme/wallpaper change saving state.json from Go
	st.LastWallpapers["_current"] = "/tmp/wp2.jpg"
	if err := SaveStateTo(path, st); err != nil {
		t.Fatalf("SaveStateTo failed: %v", err)
	}

	reloaded, err := LoadStateFrom(path)
	if err != nil {
		t.Fatalf("LoadStateFrom after save failed: %v", err)
	}
	if reloaded.AppFrecency["Firefox"] != 9 || reloaded.AppFrecency["Kitty"] != 4 {
		t.Fatalf("expected appFrecency preserved after save, got %+v", reloaded.AppFrecency)
	}
	if reloaded.LastWallpapers["_current"] != "/tmp/wp2.jpg" {
		t.Fatalf("expected updated wallpaper, got %q", reloaded.LastWallpapers["_current"])
	}
}

func TestEnsureInitSeedsBundledThemesWithoutClobbering(t *testing.T) {
	cfgHome := t.TempDir()
	dataDir := t.TempDir()
	t.Setenv("XDG_CONFIG_HOME", cfgHome)
	t.Setenv("XDG_DATA_DIRS", dataDir)

	sysThemes := filepath.Join(dataDir, AppName, "themes")
	if err := os.MkdirAll(sysThemes, 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(sysThemes, "nord.json"), []byte(`{"id":"nord","name":"Nord"}`), 0o644); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(sysThemes, "custom.json"), []byte(`{"id":"custom","name":"System"}`), 0o644); err != nil {
		t.Fatal(err)
	}

	userThemes := filepath.Join(cfgHome, AppName, "themes")
	if err := os.MkdirAll(userThemes, 0o755); err != nil {
		t.Fatal(err)
	}
	userCustom := `{"id":"custom","name":"User Edited"}`
	if err := os.WriteFile(filepath.Join(userThemes, "custom.json"), []byte(userCustom), 0o644); err != nil {
		t.Fatal(err)
	}

	if err := EnsureInit(); err != nil {
		t.Fatalf("EnsureInit failed: %v", err)
	}

	gotNord, err := os.ReadFile(filepath.Join(userThemes, "nord.json"))
	if err != nil {
		t.Fatalf("expected bundled nord.json seeded: %v", err)
	}
	if !strings.Contains(string(gotNord), `"Nord"`) {
		t.Fatalf("unexpected nord.json content: %s", string(gotNord))
	}

	gotCustom, err := os.ReadFile(filepath.Join(userThemes, "custom.json"))
	if err != nil {
		t.Fatal(err)
	}
	if string(gotCustom) != userCustom {
		t.Fatalf("expected user-modified custom.json preserved, got %q", string(gotCustom))
	}
}
