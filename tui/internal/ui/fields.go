package ui

import (
	"fmt"
	"math"
	"strings"

	"github.com/wuki/nihira-shell/tui/internal/config"
)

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
				key: "autoHide", label: "Auto-Hide Island", hint: "Hide idle pill (OLED); hover top-center edge to reveal",
				kind: kindToggle,
				getBool: func(c *config.Config) bool { return c.Island.AutoHide },
				setBool: func(c *config.Config, v bool) { c.Island.AutoHide = v },
			},
			{
				key: "autoHideDelay", label: "Auto-Hide Delay", hint: "Extra idle clock hold before hiding (0ms = fullscreen pace)",
				kind: kindInt, min: 0, max: 5000, step: 250, unit: "ms",
				getInt: func(c *config.Config) int { return c.Island.AutoHideDelayMs },
				setInt: func(c *config.Config, v int) { c.Island.AutoHideDelayMs = v },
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
				key: "hoverVisualizer", label: "Hover Bar Visualizer", hint: "Audio-reactive glow along the Hover Bar while playing (orbs, waves, or off)",
				kind: kindChoice, choices: []string{"orbs", "waves", "off"},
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
				key: "hoverCollapse", label: "Hover Collapse Delay", hint: "Grace period before hover bar collapses after mouse leaves",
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
				key: "maxResults", label: "Visible Rows", hint: "Maximum results shown in the App Launcher",
				kind: kindInt, min: 4, max: 12, step: 1, unit: "",
				getInt: func(c *config.Config) int { return c.Launcher.MaxResults },
				setInt: func(c *config.Config, v int) { c.Launcher.MaxResults = v },
			},
			{
				key: "clipboardMaxItems", label: "Clipboard History", hint: "Maximum entries kept by built-in wl-clipboard history",
				kind: kindInt, min: 20, max: 500, step: 20, unit: " items",
				getInt: func(c *config.Config) int { return c.Launcher.ClipboardMaxItems },
				setInt: func(c *config.Config, v int) { c.Launcher.ClipboardMaxItems = v },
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
				key: "themeHook", label: "onThemeChange Hook", hint: "Optional command (e.g. ~/bin/my-theme-hook {id} {surface})",
				kind: kindText,
				getStr: func(c *config.Config) string { return c.Hooks.OnThemeChange },
				setStr: func(c *config.Config, v string) { c.Hooks.OnThemeChange = strings.TrimSpace(v) },
			},
		}
	default:
		return nil
	}
}

func round2(v float64) float64 {
	return math.Round(v*100) / 100
}
