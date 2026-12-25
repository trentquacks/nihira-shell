package ui

import (
	"fmt"
	"os"
	"strings"

	tea "github.com/charmbracelet/bubbletea"

	"github.com/wuki/nihira-shell/tui/internal/config"
	"github.com/wuki/nihira-shell/tui/internal/doctor"
	"github.com/wuki/nihira-shell/tui/internal/theme"
	"github.com/wuki/nihira-shell/tui/internal/wallpaper"
)

type tabID int

const (
	tabAppearance tabID = iota
	tabIsland
	tabMedia
	tabMotion
	tabControlCenter
	tabLauncher
	tabThemes
	tabWallpaper
	tabDoctor
)

var tabNames = []string{
	"Appearance",
	"Island",
	"Media",
	"Motion",
	"Control Center",
	"Launcher",
	"Themes",
	"Wallpaper & Hooks",
	"Doctor",
}

type Model struct {
	cfg             config.Config
	defaults        config.Config
	themes          []theme.Theme
	activeTheme     theme.Theme
	extractedAccent string
	wpSwatches      []string
	checks          []doctor.Check
	tab             tabID
	cursor          int
	width           int
	height          int
	editing         bool
	editBuf         string
	confirmAction   string // "" | "tab" | "all"
	statusMsg       string
	statusIsErr     bool
}

func NewModel(cfg config.Config, themes []theme.Theme) Model {
	active := theme.Fallback()
	for _, t := range themes {
		if t.ID == cfg.Appearance.Theme {
			active = t
			break
		}
	}
	extracted := ""
	var wpSwatches []string
	if st, err := config.LoadState(); err == nil {
		extracted = st.ExtractedAccent
		wp := st.LastWallpapers["_current"]
		if wp == "" {
			wp = st.LastWallpapers[cfg.Appearance.Theme]
		}
		if wp == "" {
			wp = wallpaper.QueryCurrent()
		}
		if wp != "" {
			if pal, perr := theme.ExtractPalette(wallpaper.ExpandPath(wp), active.Mode != "light", 6); perr == nil && len(pal) > 0 {
				wpSwatches = pal
				if extracted == "" {
					extracted = pal[0]
				}
			}
		}
	}
	return Model{
		cfg:             cfg,
		defaults:        config.Default(),
		themes:          themes,
		activeTheme:     active,
		extractedAccent: extracted,
		wpSwatches:      wpSwatches,
		checks:          doctor.RunAll(),
		tab:             tabAppearance,
		width:           96,
		height:          28,
		statusMsg:       "Live-synced with ~/.config/nihira-shell/config.json",
	}
}

func (m Model) Init() tea.Cmd {
	return nil
}

func (m *Model) tabModifiedCount(t tabID) int {
	if t == tabThemes {
		if m.cfg.Appearance.Theme != m.defaults.Appearance.Theme || m.cfg.Appearance.AccentFromWallpaper != m.defaults.Appearance.AccentFromWallpaper {
			return 1
		}
		return 0
	}
	count := 0
	for _, f := range m.fieldsForTab(t) {
		if f.isModified(&m.cfg, &m.defaults) {
			count++
		}
	}
	return count
}

func (m *Model) totalModifiedCount() int {
	total := 0
	for i := 0; i < len(tabNames); i++ {
		total += m.tabModifiedCount(tabID(i))
	}
	return total
}

func (m *Model) syncActiveTheme() {
	for _, t := range m.themes {
		if t.ID == m.cfg.Appearance.Theme {
			m.activeTheme = t
			return
		}
	}
	m.activeTheme = theme.Fallback()
}

func (m *Model) itemCount() int {
	switch m.tab {
	case tabThemes:
		return len(m.themes) + 1 // +1 for first-class "Wallpaper Accent" entry at index 0
	case tabDoctor:
		return len(m.checks)
	default:
		return len(m.fieldsForTab(m.tab))
	}
}

func (m *Model) persist(msg string) {
	if err := config.Save(m.cfg); err != nil {
		m.statusMsg = "Save error: " + err.Error()
		m.statusIsErr = true
		return
	}
	config.NotifyShellReload()
	m.statusMsg = msg
	m.statusIsErr = false
}

func (m *Model) fireThemeHook(trigger string) {
	if strings.TrimSpace(m.cfg.Hooks.OnThemeChange) == "" {
		return
	}
	accent := theme.ResolveAccent(
		m.activeTheme,
		m.cfg.Appearance.AccentOverride,
		m.cfg.Appearance.AccentFromWallpaper,
		m.extractedAccent,
	)
	_ = theme.RunHook(m.cfg.Hooks.OnThemeChange, theme.HookContext{
		ThemeID:      m.activeTheme.ID,
		ThemeMode:    m.activeTheme.Mode,
		SurfaceMode:  m.cfg.Appearance.SurfaceMode,
		Accent:       accent,
		GlassOpacity: m.cfg.Appearance.GlassOpacity,
		Trigger:      trigger,
	})
}

func hookTriggerForField(key string) string {
	switch key {
	case "surfaceMode":
		return "surface"
	case "accentOverride":
		return "accent"
	default:
		return ""
	}
}

func (m *Model) selectWallpaperAccent() {
	m.cfg.Appearance.AccentFromWallpaper = true
	st, _ := config.LoadState()
	wpPath := st.LastWallpapers["_current"]
	if wpPath == "" {
		wpPath = st.LastWallpapers[m.cfg.Appearance.Theme]
	}
	if wpPath == "" {
		wpPath = wallpaper.QueryCurrent()
	}
	if wpPath != "" {
		if pal, err := theme.ExtractPalette(wallpaper.ExpandPath(wpPath), m.activeTheme.Mode != "light", 6); err == nil && len(pal) > 0 {
			st.ExtractedAccent = pal[0]
			st.LastWallpapers["_current"] = wallpaper.ExpandPath(wpPath)
			_ = config.SaveState(st)
			m.extractedAccent = pal[0]
			m.wpSwatches = pal
			m.persist("Applied Wallpaper Accent (" + pal[0] + ")")
			m.fireThemeHook("accent")
			return
		}
	}
	m.persist("Enabled Wallpaper Accent (set a wallpaper to extract color)")
	m.fireThemeHook("accent")
}

func (m *Model) selectTheme(t theme.Theme) {
	m.cfg.Appearance.Theme = t.ID
	m.cfg.Appearance.AccentFromWallpaper = false
	m.activeTheme = t
	if m.cfg.Wallpaper.LinkToTheme {
		if st, err := config.LoadState(); err == nil {
			if wpPath := st.LastWallpapers[t.ID]; wpPath != "" {
				expanded := wallpaper.ExpandPath(wpPath)
				if _, statErr := os.Stat(expanded); statErr == nil {
					_ = wallpaper.Apply(m.cfg.Wallpaper.Backend, m.cfg.Wallpaper.Transition, expanded)
					st.LastWallpapers["_current"] = expanded
					_ = config.SaveState(st)
				}
			}
		}
	}
	m.persist("Applied theme: " + t.Name)
	m.fireThemeHook("theme")
}

func (m Model) Update(msg tea.Msg) (tea.Model, tea.Cmd) {
	switch msg := msg.(type) {
	case tea.WindowSizeMsg:
		m.width = msg.Width
		m.height = msg.Height
		return m, nil

	case tea.KeyMsg:
		key := msg.String()

		if m.confirmAction != "" {
			return m.handleConfirmKey(key)
		}
		if m.editing {
			return m.handleEditKey(key, msg.Runes)
		}

		// Global navigation & actions
		switch key {
		case "q", "ctrl+c":
			return m, tea.Quit
		case "tab":
			m.tab = (m.tab + 1) % tabID(len(tabNames))
			m.cursor = 0
			return m, nil
		case "shift+tab":
			m.tab = (m.tab - 1 + tabID(len(tabNames))) % tabID(len(tabNames))
			m.cursor = 0
			return m, nil
		case "1", "2", "3", "4", "5", "6", "7", "8", "9":
			idx := int(key[0] - '1')
			if idx >= 0 && idx < len(tabNames) {
				m.tab = tabID(idx)
				m.cursor = 0
			}
			return m, nil
		case "g":
			if m.cfg.Appearance.SurfaceMode == "glass" {
				m.cfg.Appearance.SurfaceMode = "solid"
			} else {
				m.cfg.Appearance.SurfaceMode = "glass"
			}
			m.persist("Surface mode: " + strings.ToUpper(m.cfg.Appearance.SurfaceMode))
			m.fireThemeHook("surface")
			return m, nil
		case "r":
			config.NotifyShellReload()
			m.checks = doctor.RunAll()
			m.statusMsg = "Sent live reload signal to nihira-shell"
			m.statusIsErr = false
			return m, nil
		case "ctrl+r":
			m.confirmAction = "all"
			m.statusMsg = "Reset ENTIRE config to defaults? Press [y] to confirm, any other key to cancel"
			m.statusIsErr = false
			return m, nil
		case "X":
			if m.tab != tabDoctor {
				m.confirmAction = "tab"
				m.statusMsg = "Reset all settings in " + tabNames[m.tab] + "? Press [y] to confirm, any other key to cancel"
				m.statusIsErr = false
			}
			return m, nil
		case "j", "down":
			if n := m.itemCount(); n > 0 {
				m.cursor = (m.cursor + 1) % n
			}
			return m, nil
		case "k", "up":
			if n := m.itemCount(); n > 0 {
				m.cursor = (m.cursor - 1 + n) % n
			}
			return m, nil
		}

		if m.tab == tabThemes {
			return m.handleThemesTabKey(key)
		}
		if m.tab == tabDoctor {
			if key == "enter" || key == " " {
				m.checks = doctor.RunAll()
				m.statusMsg = "Re-ran system checks"
			}
			return m, nil
		}
		return m.handleFieldKey(key)
	}

	return m, nil
}

func (m Model) handleConfirmKey(key string) (tea.Model, tea.Cmd) {
	switch key {
	case "y", "Y", "enter":
		if m.confirmAction == "tab" {
			if m.tab == tabThemes {
				m.cfg.Appearance.Theme = m.defaults.Appearance.Theme
				m.cfg.Appearance.AccentFromWallpaper = false
				m.syncActiveTheme()
				m.persist("Reset Theme to default (" + m.activeTheme.Name + ")")
				m.fireThemeHook("theme")
			} else {
				for _, f := range m.fieldsForTab(m.tab) {
					f.reset(&m.cfg, &m.defaults)
				}
				m.persist("Reset all settings in " + tabNames[m.tab] + " to defaults")
				if m.tab == tabAppearance {
					m.fireThemeHook("surface")
				}
			}
		} else if m.confirmAction == "all" {
			m.cfg = config.Default()
			m.syncActiveTheme()
			m.persist("Reset entire config to defaults")
		}
		m.confirmAction = ""
	default:
		m.confirmAction = ""
		m.statusMsg = "Reset cancelled"
		m.statusIsErr = false
	}
	return m, nil
}

func (m Model) handleEditKey(key string, runes []rune) (tea.Model, tea.Cmd) {
	switch key {
	case "esc":
		m.editing = false
		m.statusMsg = "Edit cancelled"
	case "enter":
		fields := m.fieldsForTab(m.tab)
		if m.cursor >= 0 && m.cursor < len(fields) {
			prev := fields[m.cursor].getStr(&m.cfg)
			fields[m.cursor].setStr(&m.cfg, m.editBuf)
			m.persist("Updated " + fields[m.cursor].label)
			if trig := hookTriggerForField(fields[m.cursor].key); trig != "" && fields[m.cursor].getStr(&m.cfg) != prev {
				m.fireThemeHook(trig)
			}
		}
		m.editing = false
	case "backspace":
		if len(m.editBuf) > 0 {
			r := []rune(m.editBuf)
			m.editBuf = string(r[:len(r)-1])
		}
	case "ctrl+u":
		m.editBuf = ""
	default:
		if len(runes) > 0 {
			m.editBuf += string(runes)
		}
	}
	return m, nil
}

func (m Model) handleThemesTabKey(key string) (tea.Model, tea.Cmd) {
	if key == "enter" || key == " " {
		if m.cursor == 0 {
			m.selectWallpaperAccent()
		} else if m.cursor-1 >= 0 && m.cursor-1 < len(m.themes) {
			m.selectTheme(m.themes[m.cursor-1])
		}
	} else if key == "x" || key == "backspace" {
		if m.cfg.Appearance.Theme != m.defaults.Appearance.Theme || m.cfg.Appearance.AccentFromWallpaper {
			m.cfg.Appearance.Theme = m.defaults.Appearance.Theme
			m.cfg.Appearance.AccentFromWallpaper = false
			m.syncActiveTheme()
			m.persist("Reset Theme → " + m.activeTheme.Name)
			m.fireThemeHook("theme")
		} else {
			m.statusMsg = "Theme is already at default (" + m.activeTheme.Name + ")"
		}
	}
	return m, nil
}

func (m Model) handleFieldKey(key string) (tea.Model, tea.Cmd) {
	fields := m.fieldsForTab(m.tab)
	if m.cursor < 0 || m.cursor >= len(fields) {
		return m, nil
	}
	f := fields[m.cursor]

	if key == "x" || key == "backspace" {
		if f.isModified(&m.cfg, &m.defaults) {
			f.reset(&m.cfg, &m.defaults)
			m.persist(fmt.Sprintf("Reset %s → %s", f.label, f.formatDefault(&m.defaults)))
			if trig := hookTriggerForField(f.key); trig != "" {
				m.fireThemeHook(trig)
			}
		} else {
			m.statusMsg = fmt.Sprintf("%s is already at default (%s)", f.label, f.formatDefault(&m.defaults))
			m.statusIsErr = false
		}
		return m, nil
	}

	switch f.kind {
	case kindToggle:
		if key == " " || key == "enter" || key == "h" || key == "l" || key == "left" || key == "right" {
			next := !f.getBool(&m.cfg)
			f.setBool(&m.cfg, next)
			m.persist(fmt.Sprintf("%s: %v", f.label, next))
		}
	case kindInt:
		delta := 0
		if key == "l" || key == "right" || key == "+" {
			delta = int(f.step)
		} else if key == "h" || key == "left" || key == "-" {
			delta = -int(f.step)
		}
		if delta != 0 {
			v := f.getInt(&m.cfg) + delta
			if v < int(f.min) {
				v = int(f.min)
			}
			if v > int(f.max) {
				v = int(f.max)
			}
			f.setInt(&m.cfg, v)
			m.persist(fmt.Sprintf("%s: %d%s", f.label, v, f.unit))
		}
	case kindFloat:
		delta := 0.0
		if key == "l" || key == "right" || key == "+" {
			delta = f.step
		} else if key == "h" || key == "left" || key == "-" {
			delta = -f.step
		}
		if delta != 0 {
			v := round2(f.getFloat(&m.cfg) + delta)
			if v < f.min {
				v = f.min
			}
			if v > f.max {
				v = f.max
			}
			f.setFloat(&m.cfg, v)
			m.persist(fmt.Sprintf("%s: %.2f%s", f.label, v, f.unit))
		}
	case kindChoice:
		step := 0
		if key == "l" || key == "right" || key == " " || key == "enter" {
			step = 1
		} else if key == "h" || key == "left" {
			step = -1
		}
		if step != 0 && len(f.choices) > 0 {
			cur := f.getStr(&m.cfg)
			idx := 0
			for i, c := range f.choices {
				if c == cur {
					idx = i
					break
				}
			}
			next := f.choices[(idx+step+len(f.choices))%len(f.choices)]
			f.setStr(&m.cfg, next)
			m.persist(fmt.Sprintf("%s: %s", f.label, next))
			if trig := hookTriggerForField(f.key); trig != "" && next != cur {
				m.fireThemeHook(trig)
			}
		}
	case kindText:
		if key == "enter" || key == " " || key == "e" {
			m.editing = true
			m.editBuf = f.getStr(&m.cfg)
			m.statusMsg = "Editing " + f.label + " (Enter to save, Esc to cancel)"
		}
	}
	return m, nil
}
