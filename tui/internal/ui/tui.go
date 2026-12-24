package ui

import (
	"fmt"
	"math"
	"strings"

	tea "github.com/charmbracelet/bubbletea"
	"github.com/charmbracelet/lipgloss"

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

type fieldKind int

const (
	kindToggle fieldKind = iota
	kindInt
	kindFloat
	kindChoice
	kindText
)

type field struct {
	key      string
	label    string
	hint     string
	kind     fieldKind
	choices  []string
	min      float64
	max      float64
	step     float64
	unit     string
	getBool  func(*config.Config) bool
	setBool  func(*config.Config, bool)
	getInt   func(*config.Config) int
	setInt   func(*config.Config, int)
	getFloat func(*config.Config) float64
	setFloat func(*config.Config, float64)
	getStr   func(*config.Config) string
	setStr   func(*config.Config, string)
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

func (f field) isModified(cur, def *config.Config) bool {
	switch f.kind {
	case kindToggle:
		return f.getBool(cur) != f.getBool(def)
	case kindInt:
		return f.getInt(cur) != f.getInt(def)
	case kindFloat:
		return math.Abs(f.getFloat(cur)-f.getFloat(def)) > 1e-6
	case kindChoice, kindText:
		return f.getStr(cur) != f.getStr(def)
	}
	return false
}

func (f field) reset(cur, def *config.Config) {
	switch f.kind {
	case kindToggle:
		f.setBool(cur, f.getBool(def))
	case kindInt:
		f.setInt(cur, f.getInt(def))
	case kindFloat:
		f.setFloat(cur, f.getFloat(def))
	case kindChoice, kindText:
		f.setStr(cur, f.getStr(def))
	}
}

func (f field) formatDefault(def *config.Config) string {
	switch f.kind {
	case kindToggle:
		if f.getBool(def) {
			return "ON"
		}
		return "OFF"
	case kindInt:
		return fmt.Sprintf("%d%s", f.getInt(def), f.unit)
	case kindFloat:
		return fmt.Sprintf("%.2f%s", f.getFloat(def), f.unit)
	case kindChoice, kindText:
		v := f.getStr(def)
		if v == "" {
			return "(empty)"
		}
		return v
	}
	return ""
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

func (m Model) Init() tea.Cmd {
	return nil
}

func (m *Model) fieldsForTab(t tabID) []field {
	switch t {
	case tabAppearance:
		return []field{
			{
				key: "surfaceMode", label: "Surface Mode", hint: "Dynamite OLED dark pill vs translucent frosted glass",
				kind: kindChoice, choices: []string{"solid", "glass"},
				getStr: func(c *config.Config) string { return c.Appearance.SurfaceMode },
				setStr: func(c *config.Config, v string) { c.Appearance.SurfaceMode = v },
			},
			{
				key: "glassOpacity", label: "Glass Opacity", hint: "Alpha transparency when surfaceMode is glass",
				kind: kindFloat, min: 0.30, max: 1.00, step: 0.04, unit: "",
				getFloat: func(c *config.Config) float64 { return c.Appearance.GlassOpacity },
				setFloat: func(c *config.Config, v float64) { c.Appearance.GlassOpacity = round2(v) },
			},
			{
				key: "accentOverride", label: "Accent Override", hint: "Optional custom hex (e.g. #82aaff), empty = theme default",
				kind: kindText,
				getStr: func(c *config.Config) string { return c.Appearance.AccentOverride },
				setStr: func(c *config.Config, v string) { c.Appearance.AccentOverride = strings.TrimSpace(v) },
			},
			{
				key: "displayFont", label: "Display Font", hint: "Clocks, large headings & banner titles",
				kind: kindText,
				getStr: func(c *config.Config) string { return c.Appearance.DisplayFont },
				setStr: func(c *config.Config, v string) { c.Appearance.DisplayFont = strings.TrimSpace(v) },
			},
			{
				key: "bodyFont", label: "Body Font", hint: "UI labels, descriptions & notifications",
				kind: kindText,
				getStr: func(c *config.Config) string { return c.Appearance.BodyFont },
				setStr: func(c *config.Config, v string) { c.Appearance.BodyFont = strings.TrimSpace(v) },
			},
			{
				key: "monoFont", label: "Mono Font", hint: "Technical readouts & metadata",
				kind: kindText,
				getStr: func(c *config.Config) string { return c.Appearance.MonoFont },
				setStr: func(c *config.Config, v string) { c.Appearance.MonoFont = strings.TrimSpace(v) },
			},
			{
				key: "fontSize", label: "Base Font Size", hint: "Scales all shell typography proportionally",
				kind: kindInt, min: 11, max: 20, step: 1, unit: "px",
				getInt: func(c *config.Config) int { return c.Appearance.FontSize },
				setInt: func(c *config.Config, v int) { c.Appearance.FontSize = v },
			},
			{
				key: "spacingUnit", label: "Spacing Unit", hint: "Base padding & rhythm grid unit",
				kind: kindInt, min: 2, max: 8, step: 1, unit: "px",
				getInt: func(c *config.Config) int { return c.Appearance.SpacingUnit },
				setInt: func(c *config.Config, v int) { c.Appearance.SpacingUnit = v },
			},
			{
				key: "radiusPill", label: "Pill Radius", hint: "Corner radius for idle & hover capsules",
				kind: kindInt, min: 8, max: 32, step: 2, unit: "px",
				getInt: func(c *config.Config) int { return c.Appearance.RadiusPill },
				setInt: func(c *config.Config, v int) { c.Appearance.RadiusPill = v },
			},
			{
				key: "radiusMedium", label: "Panel Radius", hint: "Corner radius for expanded Control Center & Launcher",
				kind: kindInt, min: 6, max: 28, step: 2, unit: "px",
				getInt: func(c *config.Config) int { return c.Appearance.RadiusMedium },
				setInt: func(c *config.Config, v int) { c.Appearance.RadiusMedium = v },
			},
			{
				key: "borderWidth", label: "Border Width", hint: "Hairline capsule outline thickness (0 = borderless)",
				kind: kindInt, min: 0, max: 3, step: 1, unit: "px",
				getInt: func(c *config.Config) int { return c.Appearance.BorderWidth },
				setInt: func(c *config.Config, v int) { c.Appearance.BorderWidth = v },
			},
		}
	case tabIsland:
		return []field{
			{
				key: "topMargin", label: "Top Margin", hint: "Gap between top screen edge and floating capsule",
				kind: kindInt, min: 0, max: 28, step: 2, unit: "px",
				getInt: func(c *config.Config) int { return c.Island.TopMargin },
				setInt: func(c *config.Config, v int) { c.Island.TopMargin = v },
			},
			{
				key: "reserveSpace", label: "Reserve Window Space", hint: "Push tiled windows below the idle pill so they don't overlap",
				kind: kindToggle,
				getBool: func(c *config.Config) bool { return c.Island.ReserveSpace },
				setBool: func(c *config.Config, v bool) { c.Island.ReserveSpace = v },
			},
			{
				key: "reserveGap", label: "Window Space Gap", hint: "Visible breathing space below the idle pill (auto-offsets Hyprland gaps_out)",
				kind: kindInt, min: -12, max: 32, step: 2, unit: "px",
				getInt: func(c *config.Config) int { return c.Island.ReserveGap },
				setInt: func(c *config.Config, v int) { c.Island.ReserveGap = v },
			},
			{
				key: "monitorMode", label: "Monitor Mode", hint: "Show island on focused monitor or all monitors",
				kind: kindChoice, choices: []string{"focused", "all"},
				getStr: func(c *config.Config) string { return c.Island.MonitorMode },
				setStr: func(c *config.Config, v string) { c.Island.MonitorMode = v },
			},
			{
				key: "clock24h", label: "24-Hour Clock", hint: "Use 24h (00:15) vs 12h (12:15 AM)",
				kind: kindToggle,
				getBool: func(c *config.Config) bool { return c.Island.Clock24h },
				setBool: func(c *config.Config, v bool) { c.Island.Clock24h = v },
			},
			{
				key: "dateFormat", label: "Date Format", hint: "Qt date format shown on hover bar",
				kind: kindChoice, choices: []string{"ddd, MMM d", "dddd, MMMM d", "yyyy-MM-dd", "dd MMM yyyy"},
				getStr: func(c *config.Config) string { return c.Island.DateFormat },
				setStr: func(c *config.Config, v string) { c.Island.DateFormat = v },
			},
			{
				key: "scrollAction", label: "Pill Scroll Action", hint: "Action when scrolling mouse wheel over the island",
				kind: kindChoice, choices: []string{"volume", "workspace", "none"},
				getStr: func(c *config.Config) string { return c.Island.ScrollAction },
				setStr: func(c *config.Config, v string) { c.Island.ScrollAction = v },
			},
			{
				key: "mediaDot", label: "Idle Media Dot", hint: "Show subtle accent dot when media is playing",
				kind: kindToggle,
				getBool: func(c *config.Config) bool { return c.Island.IdleIndicators.MediaDot },
				setBool: func(c *config.Config, v bool) { c.Island.IdleIndicators.MediaDot = v },
			},
			{
				key: "dndDot", label: "Idle Focus/DND Dot", hint: "Show subtle indicator dot when Do Not Disturb is active",
				kind: kindToggle,
				getBool: func(c *config.Config) bool { return c.Island.IdleIndicators.DndDot },
				setBool: func(c *config.Config, v bool) { c.Island.IdleIndicators.DndDot = v },
			},
			{
				key: "notificationDot", label: "Idle Unread Dot", hint: "Show subtle indicator dot when notifications are unread",
				kind: kindToggle,
				getBool: func(c *config.Config) bool { return c.Island.IdleIndicators.NotificationDot },
				setBool: func(c *config.Config, v bool) { c.Island.IdleIndicators.NotificationDot = v },
			},
			{
				key: "lockBackend", label: "Lock Screen", hint: "Use built-in nihira-shell frosted lock screen or external hyprlock",
				kind: kindChoice, choices: []string{"builtin", "hyprlock"},
				getStr: func(c *config.Config) string { return c.Island.LockBackend },
				setStr: func(c *config.Config, v string) { c.Island.LockBackend = v },
			},
		}
	case tabMedia:
		return []field{
			{
				key: "vizStyle", label: "Card Visualizer", hint: "Beat-spawned osu-style soft orbs or fluid aurora waves on expanded media card",
				kind: kindChoice, choices: []string{"orbs", "waves", "off"},
				getStr: func(c *config.Config) string { return c.Media.VisualizerStyle },
				setStr: func(c *config.Config, v string) { c.Media.VisualizerStyle = v },
			},
			{
				key: "hoverVisualizer", label: "Hover Bar Visualizer", hint: "Audio-reactive glow along the Hover Bar while playing (waves, orbs, or off)",
				kind: kindChoice, choices: []string{"waves", "orbs", "off"},
				getStr: func(c *config.Config) string { return c.Media.HoverVisualizer },
				setStr: func(c *config.Config, v string) { c.Media.HoverVisualizer = v },
			},
			{
				key: "paletteSource", label: "Visualizer Colors", hint: "Pull colors from playing album art, current wallpaper, soft rainbow, or active theme",
				kind: kindChoice, choices: []string{"album", "wallpaper", "rainbow", "theme"},
				getStr: func(c *config.Config) string { return c.Media.PaletteSource },
				setStr: func(c *config.Config, v string) { c.Media.PaletteSource = v },
			},
			{
				key: "orbSensitivity", label: "Orb Reactivity", hint: "How easily notes & beats spawn orbs (0.10 = chill beats, 1.00 = every note)",
				kind: kindFloat, min: 0.10, max: 1.00, step: 0.05, unit: "",
				getFloat: func(c *config.Config) float64 { return c.Media.OrbSensitivity },
				setFloat: func(c *config.Config, v float64) { c.Media.OrbSensitivity = round2(v) },
			},
			{
				key: "orbDecay", label: "Orb Fade Time", hint: "How long orbs linger before fading (adapts dynamically to song sustain & pace)",
				kind: kindFloat, min: 0.60, max: 3.50, step: 0.20, unit: "s",
				getFloat: func(c *config.Config) float64 { return c.Media.OrbDecay },
				setFloat: func(c *config.Config, v float64) { c.Media.OrbDecay = round2(v) },
			},
			{
				key: "visualizerIntensity", label: "Glow Intensity", hint: "Brightness of ambient orbs & hover liquid glow (0.25 - 1.00)",
				kind: kindFloat, min: 0.25, max: 1.00, step: 0.05, unit: "",
				getFloat: func(c *config.Config) float64 { return c.Media.VisualizerIntensity },
				setFloat: func(c *config.Config, v float64) { c.Media.VisualizerIntensity = round2(v) },
			},
		}
	case tabMotion:
		return []field{
			{
				key: "enabled", label: "Enable Animations", hint: "Smoothly animate morphs and transitions",
				kind: kindToggle,
				getBool: func(c *config.Config) bool { return c.Motion.Enabled },
				setBool: func(c *config.Config, v bool) { c.Motion.Enabled = v },
			},
			{
				key: "speed", label: "Animation Speed", hint: "1.0x default · higher = snappier · lower = softer",
				kind: kindFloat, min: 0.5, max: 2.0, step: 0.1, unit: "x",
				getFloat: func(c *config.Config) float64 { return c.Motion.Speed },
				setFloat: func(c *config.Config, v float64) { c.Motion.Speed = round2(v) },
			},
			{
				key: "hoverExpand", label: "Hover Expand Delay", hint: "Wait time before idle pill expands on pointer hover",
				kind: kindInt, min: 0, max: 300, step: 20, unit: "ms",
				getInt: func(c *config.Config) int { return c.Motion.HoverExpandDelayMs },
				setInt: func(c *config.Config, v int) { c.Motion.HoverExpandDelayMs = v },
			},
			{
				key: "hoverCollapse", label: "Hover Collapse Delay", hint: "Grace period before hover bar collapses after pointer leaves",
				kind: kindInt, min: 60, max: 600, step: 20, unit: "ms",
				getInt: func(c *config.Config) int { return c.Motion.HoverCollapseDelayMs },
				setInt: func(c *config.Config, v int) { c.Motion.HoverCollapseDelayMs = v },
			},
		}
	case tabControlCenter:
		return []field{
			{
				key: "nightLightTemp", label: "Night Light Temp", hint: "Target color temperature for hyprsunset",
				kind: kindInt, min: 2500, max: 6500, step: 250, unit: "K",
				getInt: func(c *config.Config) int { return c.ControlCenter.NightLightTemp },
				setInt: func(c *config.Config, v int) { c.ControlCenter.NightLightTemp = v },
			},
			{
				key: "showBattery", label: "Battery Badge", hint: "Auto hides cleanly on desktop PCs without batteries",
				kind: kindChoice, choices: []string{"auto", "always", "never"},
				getStr: func(c *config.Config) string { return c.ControlCenter.ShowBattery },
				setStr: func(c *config.Config, v string) { c.ControlCenter.ShowBattery = v },
			},
			{
				key: "showBrightness", label: "Brightness Slider", hint: "Auto detects backlight / ddcutil and hides if unavailable",
				kind: kindChoice, choices: []string{"auto", "always", "never"},
				getStr: func(c *config.Config) string { return c.ControlCenter.ShowBrightness },
				setStr: func(c *config.Config, v string) { c.ControlCenter.ShowBrightness = v },
			},
			{
				key: "notifTimeout", label: "Notification Timeout", hint: "Default toast visibility duration",
				kind: kindInt, min: 1500, max: 12000, step: 500, unit: "ms",
				getInt: func(c *config.Config) int { return c.Notifications.TimeoutMs },
				setInt: func(c *config.Config, v int) { c.Notifications.TimeoutMs = v },
			},
		}
	case tabLauncher:
		return []field{
			{
				key: "maxResults", label: "Visible Rows", hint: "Maximum results shown in Launcher & Clipboard lists",
				kind: kindInt, min: 4, max: 12, step: 1, unit: "",
				getInt: func(c *config.Config) int { return c.Launcher.MaxResults },
				setInt: func(c *config.Config, v int) { c.Launcher.MaxResults = v },
			},
			{
				key: "calcBackend", label: "Calculator Backend", hint: "Auto uses qalc if installed, else built-in Go evaluator",
				kind: kindChoice, choices: []string{"auto", "qalc", "builtin"},
				getStr: func(c *config.Config) string { return c.Launcher.CalculatorBackend },
				setStr: func(c *config.Config, v string) { c.Launcher.CalculatorBackend = v },
			},
			{
				key: "clipBackend", label: "Clipboard Backend", hint: "Auto detects cliphist or clipse",
				kind: kindChoice, choices: []string{"auto", "cliphist", "clipse"},
				getStr: func(c *config.Config) string { return c.Launcher.ClipboardBackend },
				setStr: func(c *config.Config, v string) { c.Launcher.ClipboardBackend = v },
			},
		}
	case tabWallpaper:
		return []field{
			{
				key: "wpBackend", label: "Wallpaper Backend", hint: "Auto detects awww -> swww -> hyprpaper",
				kind: kindChoice, choices: []string{"auto", "awww", "swww", "hyprpaper"},
				getStr: func(c *config.Config) string { return c.Wallpaper.Backend },
				setStr: func(c *config.Config, v string) { c.Wallpaper.Backend = v },
			},
			{
				key: "wpDir", label: "Wallpaper Directory", hint: "Standalone wallpaper folder (default: ~/.config/nihira-shell/wallpapers)",
				kind: kindText,
				getStr: func(c *config.Config) string { return c.Wallpaper.Directory },
				setStr: func(c *config.Config, v string) { c.Wallpaper.Directory = strings.TrimSpace(v) },
			},
			{
				key: "wpLayout", label: "Picker Layout", hint: "Default wallpaper picker view (also switchable live inside the picker)",
				kind: kindChoice, choices: []string{"horizontal", "grid"},
				getStr: func(c *config.Config) string { return c.Wallpaper.Layout },
				setStr: func(c *config.Config, v string) { c.Wallpaper.Layout = v },
			},
			{
				key: "wpLinkTheme", label: "Link Wallpaper To Theme", hint: "When ON, switching themes restores that theme's last-used wallpaper",
				kind: kindToggle,
				getBool: func(c *config.Config) bool { return c.Wallpaper.LinkToTheme },
				setBool: func(c *config.Config, v bool) { c.Wallpaper.LinkToTheme = v },
			},
			{
				key: "wpTrans", label: "Transition Style", hint: "awww/swww transition animation",
				kind: kindChoice, choices: []string{"grow", "fade", "wipe", "simple", "outer"},
				getStr: func(c *config.Config) string { return c.Wallpaper.Transition },
				setStr: func(c *config.Config, v string) { c.Wallpaper.Transition = v },
			},
			{
				key: "termCmd", label: "Terminal Command", hint: "Terminal used to spawn this TUI from the island",
				kind: kindText,
				getStr: func(c *config.Config) string { return c.Terminal.Command },
				setStr: func(c *config.Config, v string) { c.Terminal.Command = strings.TrimSpace(v) },
			},
			{
				key: "themeHook", label: "onThemeChange Hook", hint: "Optional command (e.g. ~/bin/theme-ctl set-palette {id})",
				kind: kindText,
				getStr: func(c *config.Config) string { return c.Hooks.OnThemeChange },
				setStr: func(c *config.Config, v string) { c.Hooks.OnThemeChange = strings.TrimSpace(v) },
			},
		}
	default:
		return nil
	}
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
			return
		}
	}
	m.persist("Enabled Wallpaper Accent (set a wallpaper to extract color)")
}

func (m *Model) selectTheme(t theme.Theme) {
	m.cfg.Appearance.Theme = t.ID
	m.cfg.Appearance.AccentFromWallpaper = false
	m.activeTheme = t
	m.persist("Applied theme: " + t.Name)
	if m.cfg.Hooks.OnThemeChange != "" {
		_ = theme.RunHook(m.cfg.Hooks.OnThemeChange, t.ID, t.Mode, m.cfg.Appearance.SurfaceMode)
	}
}

func (m Model) Update(msg tea.Msg) (tea.Model, tea.Cmd) {
	switch msg := msg.(type) {
	case tea.WindowSizeMsg:
		m.width = msg.Width
		m.height = msg.Height
		return m, nil

	case tea.KeyMsg:
		key := msg.String()

		// Confirmation prompt for tab/full config reset
		if m.confirmAction != "" {
			switch key {
			case "y", "Y", "enter":
				if m.confirmAction == "tab" {
					if m.tab == tabThemes {
						m.cfg.Appearance.Theme = m.defaults.Appearance.Theme
						m.cfg.Appearance.AccentFromWallpaper = false
						m.syncActiveTheme()
						m.persist("Reset Theme to default (" + m.activeTheme.Name + ")")
					} else {
						for _, f := range m.fieldsForTab(m.tab) {
							f.reset(&m.cfg, &m.defaults)
						}
						m.persist("Reset all settings in " + tabNames[m.tab] + " to defaults")
					}
				} else if m.confirmAction == "all" {
					m.cfg = config.Default()
					m.syncActiveTheme()
					m.persist("Reset entire config to defaults")
				}
				m.confirmAction = ""
				return m, nil
			default:
				m.confirmAction = ""
				m.statusMsg = "Reset cancelled"
				m.statusIsErr = false
				return m, nil
			}
		}

		// Inline text editor mode
		if m.editing {
			switch key {
			case "esc":
				m.editing = false
				m.statusMsg = "Edit cancelled"
				return m, nil
			case "enter":
				fields := m.fieldsForTab(m.tab)
				if m.cursor >= 0 && m.cursor < len(fields) {
					fields[m.cursor].setStr(&m.cfg, m.editBuf)
					m.persist("Updated " + fields[m.cursor].label)
				}
				m.editing = false
				return m, nil
			case "backspace":
				if len(m.editBuf) > 0 {
					r := []rune(m.editBuf)
					m.editBuf = string(r[:len(r)-1])
				}
				return m, nil
			case "ctrl+u":
				m.editBuf = ""
				return m, nil
			default:
				if len(msg.Runes) > 0 {
					m.editBuf += string(msg.Runes)
				}
				return m, nil
			}
		}

		// Global shortcuts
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

		// Tab-specific interactions
		if m.tab == tabThemes {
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
				} else {
					m.statusMsg = "Theme is already at default (" + m.activeTheme.Name + ")"
				}
			}
			return m, nil
		}
		if m.tab == tabDoctor {
			if key == "enter" || key == " " {
				m.checks = doctor.RunAll()
				m.statusMsg = "Re-ran system checks"
			}
			return m, nil
		}

		fields := m.fieldsForTab(m.tab)
		if m.cursor < 0 || m.cursor >= len(fields) {
			return m, nil
		}
		f := fields[m.cursor]

		if key == "x" || key == "backspace" {
			if f.isModified(&m.cfg, &m.defaults) {
				f.reset(&m.cfg, &m.defaults)
				m.persist(fmt.Sprintf("Reset %s → %s", f.label, f.formatDefault(&m.defaults)))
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
			}
		case kindText:
			if key == "enter" || key == " " || key == "e" {
				m.editing = true
				m.editBuf = f.getStr(&m.cfg)
				m.statusMsg = "Editing " + f.label + " (Enter to save, Esc to cancel)"
			}
		}
	}

	return m, nil
}

func (m Model) View() string {
	c := m.activeTheme.Colors
	accent := lipgloss.Color(c.Accent)
	if m.cfg.Appearance.AccentFromWallpaper && strings.HasPrefix(m.extractedAccent, "#") && len(m.extractedAccent) == 7 {
		accent = lipgloss.Color(m.extractedAccent)
	}
	if strings.HasPrefix(m.cfg.Appearance.AccentOverride, "#") && len(m.cfg.Appearance.AccentOverride) == 7 {
		accent = lipgloss.Color(m.cfg.Appearance.AccentOverride)
	}
	fg := lipgloss.Color(c.Fg)
	muted := lipgloss.Color(c.FgMuted)
	dim := lipgloss.Color(c.FgDim)
	surf := lipgloss.Color(c.Surface)
	elev := lipgloss.Color(c.SurfaceElevated)
	green := lipgloss.Color(c.Green)
	yellow := lipgloss.Color(c.Yellow)
	red := lipgloss.Color(c.Red)

	totalW := max(72, m.width-2)
	sidebarW := 22
	contentW := max(44, totalW-sidebarW-4)

	// Header
	titleStyle := lipgloss.NewStyle().Bold(true).Foreground(fg).Padding(0, 1)
	pillStyle := lipgloss.NewStyle().
		Foreground(lipgloss.Color(c.AccentFg)).
		Background(accent).
		Bold(true).
		Padding(0, 1)
	metaStyle := lipgloss.NewStyle().Foreground(muted).Padding(0, 1)

	modCount := m.totalModifiedCount()
	modBadge := ""
	if modCount > 0 {
		modBadge = " " + lipgloss.NewStyle().
			Foreground(yellow).
			Bold(true).
			Padding(0, 1).
			Render(fmt.Sprintf("● %d modified", modCount))
	}

	activeThemeLabel := m.activeTheme.Name
	if m.cfg.Appearance.AccentFromWallpaper {
		activeThemeLabel = "Wallpaper Accent"
	}
	headerLeft := titleStyle.Render("nihira-shell") + " " +
		pillStyle.Render(strings.ToUpper(m.cfg.Appearance.SurfaceMode)) +
		metaStyle.Render("● "+activeThemeLabel) +
		modBadge

	headerBox := lipgloss.NewStyle().
		Width(totalW).
		Border(lipgloss.RoundedBorder()).
		BorderForeground(elev).
		Padding(0, 1).
		Render(headerLeft)

	// Sidebar
	var sideLines []string
	sideLines = append(sideLines, lipgloss.NewStyle().Foreground(dim).Bold(true).Render("  SECTIONS"))
	sideLines = append(sideLines, "")
	for i, name := range tabNames {
		prefix := fmt.Sprintf("%d ", i+1)
		tabMods := m.tabModifiedCount(tabID(i))
		modDot := ""
		if tabMods > 0 {
			modDot = lipgloss.NewStyle().Foreground(yellow).Render(" ●")
		}
		if tabID(i) == m.tab {
			row := lipgloss.NewStyle().
				Width(sidebarW - 2).
				Background(elev).
				Foreground(accent).
				Bold(true).
				Padding(0, 1).
				Render("▌ " + name + modDot)
			sideLines = append(sideLines, row)
		} else {
			row := lipgloss.NewStyle().
				Width(sidebarW - 2).
				Foreground(muted).
				Padding(0, 1).
				Render(prefix + name + modDot)
			sideLines = append(sideLines, row)
		}
	}

	sidebarBox := lipgloss.NewStyle().
		Width(sidebarW).
		Height(max(16, m.height-8)).
		Border(lipgloss.RoundedBorder()).
		BorderForeground(elev).
		Padding(1, 0).
		Render(strings.Join(sideLines, "\n"))

	// Main pane content
	var bodyLines []string
	bodyTitle := lipgloss.NewStyle().Bold(true).Foreground(fg).Render(tabNames[m.tab])
	bodyLines = append(bodyLines, bodyTitle)
	bodyLines = append(bodyLines, lipgloss.NewStyle().Foreground(dim).Render(strings.Repeat("─", max(10, contentW-4))))

	switch m.tab {
	case tabThemes:
		// Row 0: First-class "Wallpaper Accent" dynamic entry
		{
			selected := m.cursor == 0
			active := m.cfg.Appearance.AccentFromWallpaper
			bullet := "  "
			if active {
				bullet = lipgloss.NewStyle().Foreground(accent).Render("● ")
			}
			wpSwatches := m.wpSwatches
			if len(wpSwatches) == 0 {
				wpSwatches = m.activeTheme.Swatches
			}
			var sw strings.Builder
			for _, hex := range wpSwatches {
				sw.WriteString(lipgloss.NewStyle().Foreground(lipgloss.Color(hex)).Render("██"))
				sw.WriteString(" ")
			}
			modeTag := lipgloss.NewStyle().Foreground(dim).Render(fmt.Sprintf("%-7s", "[auto]"))
			namePart := fmt.Sprintf("%-20s", "Wallpaper Accent")
			line := fmt.Sprintf("%s%s %s  %s", bullet, namePart, modeTag, sw.String())
			style := lipgloss.NewStyle().Width(contentW - 4).Padding(0, 1)
			if selected {
				style = style.Background(elev).Foreground(fg).Bold(true)
			} else {
				style = style.Foreground(muted)
			}
			bodyLines = append(bodyLines, style.Render(line))
		}

		for i, t := range m.themes {
			rowIdx := i + 1
			selected := rowIdx == m.cursor
			active := !m.cfg.Appearance.AccentFromWallpaper && t.ID == m.cfg.Appearance.Theme

			bullet := "  "
			if active {
				bullet = lipgloss.NewStyle().Foreground(accent).Render("● ")
			}

			var swatchStr strings.Builder
			for _, hex := range t.Swatches {
				swatchStr.WriteString(lipgloss.NewStyle().Foreground(lipgloss.Color(hex)).Render("██"))
				swatchStr.WriteString(" ")
			}

			// Fixed 7-char tag width so [dark], [light], and [auto] align every swatch column cleanly
			modeTag := lipgloss.NewStyle().Foreground(dim).Render(fmt.Sprintf("%-7s", "["+t.Mode+"]"))
			namePart := fmt.Sprintf("%-20s", t.Name)
			line := fmt.Sprintf("%s%s %s  %s", bullet, namePart, modeTag, swatchStr.String())

			style := lipgloss.NewStyle().Width(contentW - 4).Padding(0, 1)
			if selected {
				style = style.Background(elev).Foreground(fg).Bold(true)
			} else {
				style = style.Foreground(muted)
			}
			bodyLines = append(bodyLines, style.Render(line))
		}
		bodyLines = append(bodyLines, "")
		if m.cfg.Appearance.Theme != m.defaults.Appearance.Theme || m.cfg.Appearance.AccentFromWallpaper {
			bodyLines = append(bodyLines, lipgloss.NewStyle().Foreground(yellow).Render("● Modified from default (Tokyo Night Moon) — press x to reset"))
		} else {
			bodyLines = append(bodyLines, lipgloss.NewStyle().Foreground(dim).Render("Press Enter to apply theme or Wallpaper Accent live."))
		}

	case tabDoctor:
		for i, chk := range m.checks {
			var badge string
			switch chk.Status {
			case doctor.StatusOK:
				badge = lipgloss.NewStyle().Foreground(green).Bold(true).Render("✓ OK  ")
			case doctor.StatusWarn:
				badge = lipgloss.NewStyle().Foreground(yellow).Bold(true).Render("! WARN")
			default:
				badge = lipgloss.NewStyle().Foreground(red).Bold(true).Render("✗ MISS")
			}
			line := fmt.Sprintf("%s  %-24s %s", badge, chk.Name, chk.Detail)
			style := lipgloss.NewStyle().Width(contentW - 4).Padding(0, 1)
			if i == m.cursor {
				style = style.Background(elev).Foreground(fg)
			} else {
				style = style.Foreground(muted)
			}
			bodyLines = append(bodyLines, style.Render(line))
		}
		bodyLines = append(bodyLines, "")
		bodyLines = append(bodyLines, lipgloss.NewStyle().Foreground(dim).Render("Run `nihira-shell doctor --lua` in terminal to print Hyprland Lua keybind snippets."))

	default:
		fields := m.fieldsForTab(m.tab)
		for i, f := range fields {
			selected := i == m.cursor
			modified := f.isModified(&m.cfg, &m.defaults)
			valStr := m.renderFieldValue(f, selected, accent, fg, muted, dim, surf)

			modMark := "  "
			if modified {
				modMark = lipgloss.NewStyle().Foreground(yellow).Bold(true).Render("● ")
			}

			labelPart := fmt.Sprintf("%-22s", f.label)
			line := modMark + labelPart + "  " + valStr

			rowStyle := lipgloss.NewStyle().Width(contentW - 4).Padding(0, 1)
			if selected {
				rowStyle = rowStyle.Background(elev).Foreground(fg).Bold(true)
			} else {
				rowStyle = rowStyle.Foreground(muted)
			}
			bodyLines = append(bodyLines, rowStyle.Render(line))

			if selected {
				if modified {
					modHint := lipgloss.NewStyle().Foreground(yellow).Render(
						fmt.Sprintf("modified · default: %s (press x to reset)", f.formatDefault(&m.defaults)),
					)
					if f.hint != "" {
						bodyLines = append(bodyLines, lipgloss.NewStyle().Foreground(dim).Padding(0, 2).Render("↳ "+f.hint+"  ·  ")+modHint)
					} else {
						bodyLines = append(bodyLines, lipgloss.NewStyle().Padding(0, 2).Render("↳ "+modHint))
					}
				} else if f.hint != "" {
					bodyLines = append(bodyLines, lipgloss.NewStyle().Foreground(dim).Padding(0, 2).Render("↳ "+f.hint))
				}
			}
		}
	}

	contentBox := lipgloss.NewStyle().
		Width(contentW).
		Height(max(16, m.height-8)).
		Border(lipgloss.RoundedBorder()).
		BorderForeground(elev).
		Padding(1, 1).
		Render(strings.Join(bodyLines, "\n"))

	// Footer
	statusColor := green
	if m.statusIsErr {
		statusColor = red
	} else if m.confirmAction != "" {
		statusColor = yellow
	}
	statusText := lipgloss.NewStyle().Foreground(statusColor).Render("● " + m.statusMsg)
	helpText := lipgloss.NewStyle().Foreground(dim).Render("Tab/1-9 tabs · j/k move · h/l adjust · x reset field · X reset tab · Ctrl+R reset all · g glass · r reload · q quit")
	footer := lipgloss.NewStyle().Width(totalW).Padding(0, 1).Render(statusText + "\n" + helpText)

	return lipgloss.JoinVertical(
		lipgloss.Left,
		headerBox,
		lipgloss.JoinHorizontal(lipgloss.Top, sidebarBox, " ", contentBox),
		footer,
	)
}

func (m Model) renderFieldValue(f field, selected bool, accent, fg, muted, dim, surf lipgloss.Color) string {
	switch f.kind {
	case kindToggle:
		if f.getBool(&m.cfg) {
			return lipgloss.NewStyle().Foreground(accent).Bold(true).Render("[● ON ]")
		}
		return lipgloss.NewStyle().Foreground(dim).Render("[○ OFF]")

	case kindInt:
		v := f.getInt(&m.cfg)
		bar := renderSlider(float64(v), f.min, f.max, 14, accent, dim)
		return fmt.Sprintf("%s  %d%s", bar, v, f.unit)

	case kindFloat:
		v := f.getFloat(&m.cfg)
		bar := renderSlider(v, f.min, f.max, 14, accent, dim)
		return fmt.Sprintf("%s  %.2f%s", bar, v, f.unit)

	case kindChoice:
		cur := f.getStr(&m.cfg)
		var parts []string
		for _, opt := range f.choices {
			if opt == cur {
				parts = append(parts, lipgloss.NewStyle().Foreground(accent).Bold(true).Render("["+opt+"]"))
			} else {
				parts = append(parts, lipgloss.NewStyle().Foreground(dim).Render(opt))
			}
		}
		return strings.Join(parts, " ")

	case kindText:
		if selected && m.editing {
			return lipgloss.NewStyle().Background(surf).Foreground(accent).Render(" " + m.editBuf + "▏ ")
		}
		val := f.getStr(&m.cfg)
		if val == "" {
			return lipgloss.NewStyle().Foreground(dim).Italic(true).Render("(none — Enter to edit)")
		}
		return lipgloss.NewStyle().Foreground(fg).Render(val)
	}
	return ""
}

func renderSlider(val, minV, maxV float64, width int, accent, dim lipgloss.Color) string {
	ratio := 0.0
	if maxV > minV {
		ratio = (val - minV) / (maxV - minV)
	}
	if ratio < 0 {
		ratio = 0
	}
	if ratio > 1 {
		ratio = 1
	}
	filled := int(math.Round(ratio * float64(width)))
	empty := width - filled
	return lipgloss.NewStyle().Foreground(accent).Render(strings.Repeat("━", filled)) +
		lipgloss.NewStyle().Foreground(dim).Render(strings.Repeat("─", empty))
}

func round2(v float64) float64 {
	return math.Round(v*100) / 100
}
