package ui

import (
	"strings"
	"testing"

	tea "github.com/charmbracelet/bubbletea"

	"github.com/wuki/nihira-shell/tui/internal/config"
	"github.com/wuki/nihira-shell/tui/internal/theme"
)

func TestTUIModelNavigationAndRender(t *testing.T) {
	t.Setenv("XDG_CONFIG_HOME", t.TempDir())

	cfg := config.Default()
	themes := []theme.Theme{
		theme.Fallback(),
		{
			ID:       "oled-obsidian",
			Name:     "OLED Obsidian",
			Mode:     "dark",
			Colors:   theme.Fallback().Colors,
			Swatches: []string{"#fb7185", "#facc15", "#4ade80"},
		},
	}

	m := NewModel(cfg, themes)
	out := m.View()
	if !strings.Contains(out, "nihira-shell") || !strings.Contains(out, "SOLID") {
		t.Fatalf("expected header with nihira-shell and SOLID, got:\n%s", out)
	}

	// Quick glass toggle ('g')
	next, _ := m.Update(tea.KeyMsg{Type: tea.KeyRunes, Runes: []rune{'g'}})
	m = next.(Model)
	if m.cfg.Appearance.SurfaceMode != "glass" {
		t.Fatalf("expected surfaceMode=glass after 'g', got %q", m.cfg.Appearance.SurfaceMode)
	}

	// Switch to Themes tab ('7') — index 0 is Wallpaper Accent, index 1 is Tokyo Night Moon, index 2 is OLED Obsidian
	next, _ = m.Update(tea.KeyMsg{Type: tea.KeyRunes, Runes: []rune{'7'}})
	m = next.(Model)
	next, _ = m.Update(tea.KeyMsg{Type: tea.KeyRunes, Runes: []rune{'j'}})
	m = next.(Model)
	next, _ = m.Update(tea.KeyMsg{Type: tea.KeyRunes, Runes: []rune{'j'}})
	m = next.(Model)
	next, _ = m.Update(tea.KeyMsg{Type: tea.KeyEnter})
	m = next.(Model)
	if m.cfg.Appearance.Theme != "oled-obsidian" {
		t.Fatalf("expected theme=oled-obsidian, got %q", m.cfg.Appearance.Theme)
	}
	if !strings.Contains(m.View(), "OLED Obsidian") {
		t.Fatalf("expected rendered TUI to reflect active theme OLED Obsidian")
	}

	// Verify config persisted atomically to temp XDG_CONFIG_HOME
	loaded, err := config.Load()
	if err != nil {
		t.Fatalf("config.Load failed: %v", err)
	}
	if loaded.Appearance.Theme != "oled-obsidian" || loaded.Appearance.SurfaceMode != "glass" {
		t.Fatalf("persisted config mismatch: %+v", loaded.Appearance)
	}

	// Verify modified indicator count & badge show up (surfaceMode + theme = 2 modified)
	if got := m.totalModifiedCount(); got != 2 {
		t.Fatalf("expected 2 modified settings, got %d", got)
	}
	if !strings.Contains(m.View(), "2 modified") {
		t.Fatalf("expected header badge '2 modified' in view")
	}

	// Single-field reset ('x') on Themes tab resets theme back to default
	next, _ = m.Update(tea.KeyMsg{Type: tea.KeyRunes, Runes: []rune{'x'}})
	m = next.(Model)
	if m.cfg.Appearance.Theme != config.Default().Appearance.Theme {
		t.Fatalf("expected theme reset to default, got %q", m.cfg.Appearance.Theme)
	}

	// Switch back to Appearance tab ('1') and reset Surface Mode (first field) with 'x'
	next, _ = m.Update(tea.KeyMsg{Type: tea.KeyRunes, Runes: []rune{'1'}})
	m = next.(Model)
	next, _ = m.Update(tea.KeyMsg{Type: tea.KeyRunes, Runes: []rune{'x'}})
	m = next.(Model)
	if m.cfg.Appearance.SurfaceMode != "solid" {
		t.Fatalf("expected surfaceMode reset to solid, got %q", m.cfg.Appearance.SurfaceMode)
	}
	if got := m.totalModifiedCount(); got != 0 {
		t.Fatalf("expected 0 modified settings after resets, got %d", got)
	}

	// Modify two fields in Appearance and test tab reset ('X' + 'y')
	next, _ = m.Update(tea.KeyMsg{Type: tea.KeyRunes, Runes: []rune{'g'}})
	m = next.(Model)
	next, _ = m.Update(tea.KeyMsg{Type: tea.KeyRunes, Runes: []rune{'j'}})
	m = next.(Model)
	next, _ = m.Update(tea.KeyMsg{Type: tea.KeyRunes, Runes: []rune{'l'}})
	m = next.(Model)
	if m.tabModifiedCount(tabAppearance) != 2 {
		t.Fatalf("expected 2 modified in Appearance, got %d", m.tabModifiedCount(tabAppearance))
	}
	next, _ = m.Update(tea.KeyMsg{Type: tea.KeyRunes, Runes: []rune{'X'}})
	m = next.(Model)
	next, _ = m.Update(tea.KeyMsg{Type: tea.KeyRunes, Runes: []rune{'y'}})
	m = next.(Model)
	if m.tabModifiedCount(tabAppearance) != 0 {
		t.Fatalf("expected 0 modified in Appearance after tab reset, got %d", m.tabModifiedCount(tabAppearance))
	}

	// Test full reset cancellation ('ctrl+r' then 'n') vs confirm ('ctrl+r' then 'y')
	next, _ = m.Update(tea.KeyMsg{Type: tea.KeyRunes, Runes: []rune{'g'}})
	m = next.(Model)
	next, _ = m.Update(tea.KeyMsg{Type: tea.KeyCtrlR})
	m = next.(Model)
	next, _ = m.Update(tea.KeyMsg{Type: tea.KeyRunes, Runes: []rune{'n'}})
	m = next.(Model)
	if m.cfg.Appearance.SurfaceMode != "glass" {
		t.Fatalf("expected cancelled full reset to keep glass")
	}
	next, _ = m.Update(tea.KeyMsg{Type: tea.KeyCtrlR})
	m = next.(Model)
	next, _ = m.Update(tea.KeyMsg{Type: tea.KeyRunes, Runes: []rune{'y'}})
	m = next.(Model)
	if m.cfg.Appearance.SurfaceMode != "solid" || m.totalModifiedCount() != 0 {
		t.Fatalf("expected confirmed full reset to restore all defaults")
	}
}
