package ui

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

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

	// Switch to Island tab ('2') and verify Auto-Hide Island toggle & Auto-Hide Delay slider
	next, _ = m.Update(tea.KeyMsg{Type: tea.KeyRunes, Runes: []rune{'2'}})
	m = next.(Model)
	// Row 0 = Top Margin, Row 1 = Auto-Hide Island, Row 2 = Auto-Hide Delay
	next, _ = m.Update(tea.KeyMsg{Type: tea.KeyRunes, Runes: []rune{'j'}})
	m = next.(Model)
	next, _ = m.Update(tea.KeyMsg{Type: tea.KeySpace})
	m = next.(Model)
	if !m.cfg.Island.AutoHide {
		t.Fatalf("expected Island.AutoHide=true after toggling row 1")
	}
	next, _ = m.Update(tea.KeyMsg{Type: tea.KeyRunes, Runes: []rune{'j'}})
	m = next.(Model)
	next, _ = m.Update(tea.KeyMsg{Type: tea.KeyRunes, Runes: []rune{'l'}})
	m = next.(Model)
	if m.cfg.Island.AutoHideDelayMs != 250 {
		t.Fatalf("expected Island.AutoHideDelayMs=250 after stepping right, got %d", m.cfg.Island.AutoHideDelayMs)
	}
	if m.tabModifiedCount(tabIsland) != 2 {
		t.Fatalf("expected 2 modified settings in Island tab, got %d", m.tabModifiedCount(tabIsland))
	}
	loadedIsland, err := config.Load()
	if err != nil {
		t.Fatalf("config.Load after island edit failed: %v", err)
	}
	if !loadedIsland.Island.AutoHide || loadedIsland.Island.AutoHideDelayMs != 250 {
		t.Fatalf("persisted island auto-hide mismatch: (%v, %d)", loadedIsland.Island.AutoHide, loadedIsland.Island.AutoHideDelayMs)
	}
	// Reset both fields back to defaults via 'x'
	next, _ = m.Update(tea.KeyMsg{Type: tea.KeyRunes, Runes: []rune{'x'}})
	m = next.(Model)
	next, _ = m.Update(tea.KeyMsg{Type: tea.KeyRunes, Runes: []rune{'k'}})
	m = next.(Model)
	next, _ = m.Update(tea.KeyMsg{Type: tea.KeyRunes, Runes: []rune{'x'}})
	m = next.(Model)
	if m.cfg.Island.AutoHide || m.cfg.Island.AutoHideDelayMs != 0 || m.tabModifiedCount(tabIsland) != 0 {
		t.Fatalf("expected island auto-hide settings reset to defaults, got (%v, %d, mod=%d)", m.cfg.Island.AutoHide, m.cfg.Island.AutoHideDelayMs, m.tabModifiedCount(tabIsland))
	}
}

func TestTUIViewFitsTerminalHeight(t *testing.T) {
	t.Setenv("XDG_CONFIG_HOME", t.TempDir())
	cfg := config.Default()
	m := NewModel(cfg, []theme.Theme{theme.Fallback()})

	for _, sz := range [][2]int{{96, 28}, {88, 24}, {110, 30}} {
		next, _ := m.Update(tea.WindowSizeMsg{Width: sz[0], Height: sz[1]})
		m = next.(Model)
		for tab := 0; tab < len(tabNames); tab++ {
			m.tab = tabID(tab)
			m.cursor = 0
			out := m.View()
			lines := strings.Count(out, "\n") + 1
			if lines > sz[1] {
				t.Fatalf("tab %q at %dx%d rendered %d lines (exceeds terminal height %d)", tabNames[tab], sz[0], sz[1], lines, sz[1])
			}
			if !strings.Contains(out, "nihira-shell") {
				t.Fatalf("tab %q at %dx%d missing header", tabNames[tab], sz[0], sz[1])
			}
		}
	}

	// Ensure Themes tab renders every theme row + all 6 swatches on a single unwrapped line at 88 cols
	next, _ := m.Update(tea.WindowSizeMsg{Width: 88, Height: 26})
	m = next.(Model)
	m.tab = tabThemes
	for _, row := range m.renderThemesTab(88-2-24-4, m.activePalette()) {
		if strings.Contains(row, "\n") {
			t.Fatalf("themes row wrapped unexpectedly at 88 cols:\n%s", row)
		}
	}

	// Ensure Doctor tab renders every row cleanly on a single unwrapped line at 88 cols
	m.tab = tabDoctor
	for _, row := range m.renderDoctorTab(88-2-24-4, m.activePalette()) {
		if strings.Contains(row, "\n") {
			t.Fatalf("doctor row wrapped unexpectedly at 88 cols:\n%s", row)
		}
	}
}

func TestTUIHookTriggersAndAvoidsOpacitySpam(t *testing.T) {
	t.Setenv("XDG_CONFIG_HOME", t.TempDir())
	logFile := filepath.Join(t.TempDir(), "hook.log")

	cfg := config.Default()
	cfg.Hooks.OnThemeChange = `printf '%s:%s:%s\n' "$NIHIRA_TRIGGER" "$NIHIRA_THEME" "$NIHIRA_SURFACE" >> ` + logFile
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

	waitLines := func(want int) []string {
		t.Helper()
		deadline := time.Now().Add(2 * time.Second)
		for time.Now().Before(deadline) {
			if raw, err := os.ReadFile(logFile); err == nil {
				lines := strings.Split(strings.TrimSpace(string(raw)), "\n")
				if len(lines) >= want && lines[0] != "" {
					return lines
				}
			}
			time.Sleep(20 * time.Millisecond)
		}
		raw, _ := os.ReadFile(logFile)
		t.Fatalf("timed out waiting for %d hook lines; got %q", want, string(raw))
		return nil
	}

	// 1. Pressing 'g' should fire surface trigger
	next, _ := m.Update(tea.KeyMsg{Type: tea.KeyRunes, Runes: []rune{'g'}})
	m = next.(Model)
	lines := waitLines(1)
	if lines[0] != "surface:tokyo-night-moon:glass" {
		t.Fatalf("unexpected hook line after 'g': %q", lines[0])
	}

	// 2. Adjusting glassOpacity (row 1 on Appearance tab) should NOT fire hook
	next, _ = m.Update(tea.KeyMsg{Type: tea.KeyRunes, Runes: []rune{'j'}})
	m = next.(Model)
	next, _ = m.Update(tea.KeyMsg{Type: tea.KeyRunes, Runes: []rune{'l'}})
	m = next.(Model)
	time.Sleep(150 * time.Millisecond)
	raw, _ := os.ReadFile(logFile)
	if got := len(strings.Split(strings.TrimSpace(string(raw)), "\n")); got != 1 {
		t.Fatalf("expected glassOpacity slider not to fire hook, got %d lines: %q", got, string(raw))
	}

	// 3. Selecting a theme on Themes tab should fire theme trigger
	next, _ = m.Update(tea.KeyMsg{Type: tea.KeyRunes, Runes: []rune{'7'}})
	m = next.(Model)
	next, _ = m.Update(tea.KeyMsg{Type: tea.KeyRunes, Runes: []rune{'j'}})
	m = next.(Model)
	next, _ = m.Update(tea.KeyMsg{Type: tea.KeyRunes, Runes: []rune{'j'}})
	m = next.(Model)
	next, _ = m.Update(tea.KeyMsg{Type: tea.KeyEnter})
	m = next.(Model)
	lines = waitLines(2)
	if lines[1] != "theme:oled-obsidian:glass" {
		t.Fatalf("unexpected hook line after theme select: %q", lines[1])
	}
}
