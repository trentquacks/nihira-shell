package config

import (
	"context"
	"encoding/json"
	"errors"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"time"
)

const AppName = "nihira-shell"

type Config struct {
	Version       int                 `json:"version"`
	Appearance    AppearanceConfig    `json:"appearance"`
	Motion        MotionConfig        `json:"motion"`
	Island        IslandConfig        `json:"island"`
	Media         MediaConfig         `json:"media"`
	ControlCenter ControlCenterConfig `json:"controlCenter"`
	Launcher      LauncherConfig      `json:"launcher"`
	Notifications NotificationsConfig `json:"notifications"`
	Wallpaper     WallpaperConfig     `json:"wallpaper"`
	Terminal      TerminalConfig      `json:"terminal"`
	Hooks         HooksConfig         `json:"hooks"`
}

type MediaConfig struct {
	VisualizerStyle     string  `json:"visualizerStyle"`     // "orbs" | "waves" | "off"
	HoverVisualizer     string  `json:"hoverVisualizer"`     // "waves" | "orbs" | "off"
	HoverWaves          *bool   `json:"hoverWaves,omitempty"` // legacy migration field
	PaletteSource       string  `json:"paletteSource"`       // "album" | "wallpaper" | "rainbow" | "theme"
	OrbSensitivity      float64 `json:"orbSensitivity"`      // 0.10 .. 1.00
	OrbDecay            float64 `json:"orbDecay"`            // 0.60 .. 3.50 seconds
	VisualizerIntensity float64 `json:"visualizerIntensity"` // 0.25 .. 1.00
}

type AppearanceConfig struct {
	Theme               string  `json:"theme"`
	SurfaceMode         string  `json:"surfaceMode"`
	GlassOpacity        float64 `json:"glassOpacity"`
	AccentFromWallpaper bool    `json:"accentFromWallpaper"`
	AccentOverride      string  `json:"accentOverride"`
	DisplayFont         string  `json:"displayFont"`
	BodyFont            string  `json:"bodyFont"`
	MonoFont            string  `json:"monoFont"`
	FontSize            int     `json:"fontSize"`
	RadiusMedium        int     `json:"radiusMedium"`
	RadiusPill          int     `json:"radiusPill"`
	BorderWidth         int     `json:"borderWidth"`
}

type MotionConfig struct {
	Enabled              bool    `json:"enabled"`
	Speed                float64 `json:"speed"`
	HoverExpandDelayMs   int     `json:"hoverExpandDelayMs"`
	HoverCollapseDelayMs int     `json:"hoverCollapseDelayMs"`
}

type IslandConfig struct {
	TopMargin       int                  `json:"topMargin"`
	AutoHide        bool                 `json:"autoHide"`
	AutoHideDelayMs int                  `json:"autoHideDelayMs"`
	ReserveSpace    bool                 `json:"reserveSpace"`
	ReserveGap      int                  `json:"reserveGap"`
	MonitorMode     string               `json:"monitorMode"`
	ScrollAction    string               `json:"scrollAction"`
	Clock24h        bool                 `json:"clock24h"`
	DateFormat      string               `json:"dateFormat"`
	LockBackend     string               `json:"lockBackend"` // "builtin" | "hyprlock"
	IdleIndicators  IdleIndicatorsConfig `json:"idleIndicators"`
}

type IdleIndicatorsConfig struct {
	MediaDot        bool `json:"mediaDot"`
	DndDot          bool `json:"dndDot"`
	NotificationDot bool `json:"notificationDot"`
}

type ControlCenterConfig struct {
	NightLightTemp int    `json:"nightLightTemp"`
	ShowBattery    string `json:"showBattery"`
	ShowBrightness string `json:"showBrightness"`
}

type LauncherConfig struct {
	MaxResults        int `json:"maxResults"`
	ClipboardMaxItems int `json:"clipboardMaxItems"`
}

type NotificationsConfig struct {
	TimeoutMs int `json:"timeoutMs"`
}

type WallpaperConfig struct {
	Backend     string `json:"backend"`
	Directory   string `json:"directory"`
	Transition  string `json:"transition"`
	Layout      string `json:"layout"`
	LinkToTheme bool   `json:"linkToTheme"`
}

type TerminalConfig struct {
	Command    string `json:"command"`
	FloatClass string `json:"floatClass"`
}

type HooksConfig struct {
	OnThemeChange string `json:"onThemeChange"`
}

type State struct {
	DND             bool              `json:"dnd"`
	NightLight      bool              `json:"nightLight"`
	ExtractedAccent string            `json:"extractedAccent"`
	LastWallpapers  map[string]string `json:"lastWallpapers"`
	AppFrecency     map[string]int    `json:"appFrecency"`
}

func Default() Config {
	return Config{
		Version: 1,
		Appearance: AppearanceConfig{
			Theme:               "tokyo-night-moon",
			SurfaceMode:         "solid",
			GlassOpacity:        0.78,
			AccentFromWallpaper: false,
			AccentOverride:      "",
			DisplayFont:         "SF Pro Rounded",
			BodyFont:            "SF Pro Rounded",
			MonoFont:            "JetBrainsMono Nerd Font",
			FontSize:            14,
			RadiusMedium:        16,
			RadiusPill:          22,
			BorderWidth:         1,
		},
		Motion: MotionConfig{
			Enabled:              true,
			Speed:                1.0,
			HoverExpandDelayMs:   60,
			HoverCollapseDelayMs: 220,
		},
		Island: IslandConfig{
			TopMargin:       8,
			AutoHide:        false,
			AutoHideDelayMs: 0,
			ReserveSpace:    false,
			ReserveGap:      8,
			MonitorMode:     "focused",
			ScrollAction:    "volume",
			Clock24h:        true,
			DateFormat:      "ddd, MMM d",
			LockBackend:     "builtin",
			IdleIndicators: IdleIndicatorsConfig{
				MediaDot:        true,
				DndDot:          true,
				NotificationDot: true,
			},
		},
		Media: MediaConfig{
			VisualizerStyle:     "orbs",
			HoverVisualizer:     "waves",
			PaletteSource:       "album",
			OrbSensitivity:      0.38,
			OrbDecay:            1.80,
			VisualizerIntensity: 0.78,
		},
		ControlCenter: ControlCenterConfig{
			NightLightTemp: 4000,
			ShowBattery:    "auto",
			ShowBrightness: "auto",
		},
		Launcher: LauncherConfig{
			MaxResults:        7,
			ClipboardMaxItems: 100,
		},
		Notifications: NotificationsConfig{
			TimeoutMs: 5000,
		},
		Wallpaper: WallpaperConfig{
			Backend:     "auto",
			Directory:   "~/.config/nihira-shell/wallpapers",
			Transition:  "grow",
			Layout:      "horizontal",
			LinkToTheme: false,
		},
		Terminal: TerminalConfig{
			Command:    "kitty",
			FloatClass: "nihira-shell-tui",
		},
		Hooks: HooksConfig{
			OnThemeChange: "",
		},
	}
}

func DefaultState() State {
	return State{
		DND:             false,
		NightLight:      false,
		ExtractedAccent: "",
		LastWallpapers:  map[string]string{},
		AppFrecency:     map[string]int{},
	}
}

func ConfigDir() string {
	if xdg := os.Getenv("XDG_CONFIG_HOME"); xdg != "" {
		return filepath.Join(xdg, AppName)
	}
	home, _ := os.UserHomeDir()
	return filepath.Join(home, ".config", AppName)
}

func ConfigPath() string {
	return filepath.Join(ConfigDir(), "config.json")
}

func StatePath() string {
	return filepath.Join(ConfigDir(), "state.json")
}

func ThemesDir() string {
	return filepath.Join(ConfigDir(), "themes")
}

func WallpapersDir() string {
	return filepath.Join(ConfigDir(), "wallpapers")
}

func Load() (Config, error) {
	return LoadFrom(ConfigPath())
}

func LoadFrom(path string) (Config, error) {
	cfg := Default()
	data, err := os.ReadFile(path)
	if err != nil {
		if errors.Is(err, os.ErrNotExist) {
			return cfg, nil
		}
		return cfg, err
	}
	if err := json.Unmarshal(data, &cfg); err != nil {
		return cfg, err
	}
	if cfg.Media.HoverWaves != nil && !*cfg.Media.HoverWaves {
		var raw struct {
			Media struct {
				HoverVisualizer *string `json:"hoverVisualizer"`
			} `json:"media"`
		}
		if json.Unmarshal(data, &raw) == nil && raw.Media.HoverVisualizer == nil {
			cfg.Media.HoverVisualizer = "off"
		}
	}
	cfg.Normalize()
	return cfg, nil
}

func (c *Config) Normalize() {
	if c.Version < 1 {
		c.Version = 1
	}
	if c.Appearance.SurfaceMode != "solid" && c.Appearance.SurfaceMode != "glass" {
		c.Appearance.SurfaceMode = "solid"
	}
	if c.Appearance.GlassOpacity < 0.25 {
		c.Appearance.GlassOpacity = 0.25
	}
	if c.Appearance.GlassOpacity > 1.0 {
		c.Appearance.GlassOpacity = 1.0
	}
	if c.Appearance.FontSize < 10 {
		c.Appearance.FontSize = 10
	}
	if c.Appearance.FontSize > 22 {
		c.Appearance.FontSize = 22
	}
	if c.Appearance.BorderWidth < 0 {
		c.Appearance.BorderWidth = 0
	}
	if c.Appearance.BorderWidth > 3 {
		c.Appearance.BorderWidth = 3
	}
	if c.Motion.Speed < 0.25 {
		c.Motion.Speed = 0.25
	}
	if c.Motion.Speed > 3.0 {
		c.Motion.Speed = 3.0
	}
	if c.Island.AutoHideDelayMs < 0 {
		c.Island.AutoHideDelayMs = 0
	}
	if c.Island.AutoHideDelayMs > 5000 {
		c.Island.AutoHideDelayMs = 5000
	}
	if c.Island.ReserveGap < -12 {
		c.Island.ReserveGap = -12
	}
	if c.Island.ReserveGap > 32 {
		c.Island.ReserveGap = 32
	}
	if c.Island.LockBackend != "builtin" && c.Island.LockBackend != "hyprlock" {
		c.Island.LockBackend = "builtin"
	}
	if c.Wallpaper.Layout != "horizontal" && c.Wallpaper.Layout != "grid" {
		c.Wallpaper.Layout = "horizontal"
	}
	if c.Wallpaper.Directory == "" || c.Wallpaper.Directory == "~/Pictures/Wallpapers" {
		c.Wallpaper.Directory = "~/.config/nihira-shell/wallpapers"
	}
	if c.Media.VisualizerStyle != "orbs" && c.Media.VisualizerStyle != "waves" && c.Media.VisualizerStyle != "off" {
		c.Media.VisualizerStyle = "orbs"
	}
	if c.Media.HoverVisualizer == "" && c.Media.HoverWaves != nil && !*c.Media.HoverWaves {
		c.Media.HoverVisualizer = "off"
	}
	c.Media.HoverWaves = nil
	if c.Media.HoverVisualizer != "waves" && c.Media.HoverVisualizer != "orbs" && c.Media.HoverVisualizer != "off" {
		c.Media.HoverVisualizer = "waves"
	}
	if c.Media.PaletteSource != "album" && c.Media.PaletteSource != "wallpaper" && c.Media.PaletteSource != "rainbow" && c.Media.PaletteSource != "theme" {
		c.Media.PaletteSource = "album"
	}
	if c.Media.OrbSensitivity < 0.10 {
		c.Media.OrbSensitivity = 0.10
	}
	if c.Media.OrbSensitivity > 1.0 {
		c.Media.OrbSensitivity = 1.0
	}
	if c.Media.OrbDecay <= 0 {
		c.Media.OrbDecay = 1.80
	}
	if c.Media.OrbDecay < 0.60 {
		c.Media.OrbDecay = 0.60
	}
	if c.Media.OrbDecay > 3.50 {
		c.Media.OrbDecay = 3.50
	}
	if c.Media.VisualizerIntensity <= 0 {
		c.Media.VisualizerIntensity = 0.78
	}
	if c.Media.VisualizerIntensity < 0.25 {
		c.Media.VisualizerIntensity = 0.25
	}
	if c.Media.VisualizerIntensity > 1.0 {
		c.Media.VisualizerIntensity = 1.0
	}
	if c.ControlCenter.NightLightTemp < 2000 {
		c.ControlCenter.NightLightTemp = 2000
	}
	if c.ControlCenter.NightLightTemp > 6500 {
		c.ControlCenter.NightLightTemp = 6500
	}
	if c.Launcher.MaxResults < 3 {
		c.Launcher.MaxResults = 3
	}
	if c.Launcher.MaxResults > 15 {
		c.Launcher.MaxResults = 15
	}
	if c.Launcher.ClipboardMaxItems <= 0 {
		c.Launcher.ClipboardMaxItems = 100
	}
	if c.Launcher.ClipboardMaxItems < 20 {
		c.Launcher.ClipboardMaxItems = 20
	}
	if c.Launcher.ClipboardMaxItems > 500 {
		c.Launcher.ClipboardMaxItems = 500
	}
	if c.Terminal.FloatClass == "" || c.Terminal.FloatClass == "nihira-tui" {
		c.Terminal.FloatClass = "nihira-shell-tui"
	}
}

func Save(cfg Config) error {
	return SaveTo(ConfigPath(), cfg)
}

func SaveTo(path string, cfg Config) error {
	cfg.Normalize()
	return writeJSONAtomic(path, cfg)
}

func LoadState() (State, error) {
	return LoadStateFrom(StatePath())
}

func LoadStateFrom(path string) (State, error) {
	st := DefaultState()
	data, err := os.ReadFile(path)
	if err != nil {
		if errors.Is(err, os.ErrNotExist) {
			return st, nil
		}
		return st, err
	}
	if err := json.Unmarshal(data, &st); err != nil {
		return st, err
	}
	if st.LastWallpapers == nil {
		st.LastWallpapers = map[string]string{}
	}
	if st.AppFrecency == nil {
		st.AppFrecency = map[string]int{}
	}
	return st, nil
}

func SaveState(st State) error {
	return SaveStateTo(StatePath(), st)
}

func SaveStateTo(path string, st State) error {
	if st.LastWallpapers == nil {
		st.LastWallpapers = map[string]string{}
	}
	if st.AppFrecency == nil {
		st.AppFrecency = map[string]int{}
	}
	return writeJSONAtomic(path, st)
}

func EnsureInit() error {
	if err := os.MkdirAll(ThemesDir(), 0o755); err != nil {
		return err
	}
	seedBundledThemes(ThemesDir())
	if err := os.MkdirAll(WallpapersDir(), 0o755); err != nil {
		return err
	}
	if _, err := os.Stat(ConfigPath()); errors.Is(err, os.ErrNotExist) {
		if err := Save(Default()); err != nil {
			return err
		}
	}
	if _, err := os.Stat(StatePath()); errors.Is(err, os.ErrNotExist) {
		if err := SaveState(DefaultState()); err != nil {
			return err
		}
	}
	return nil
}

func systemThemeDirs() []string {
	dataDirs := strings.TrimSpace(os.Getenv("XDG_DATA_DIRS"))
	if dataDirs == "" {
		dataDirs = "/usr/local/share:/usr/share"
	}
	var out []string
	for _, d := range filepath.SplitList(dataDirs) {
		if strings.TrimSpace(d) == "" {
			continue
		}
		out = append(out, filepath.Join(d, AppName, "themes"))
	}
	return out
}

func seedBundledThemes(dstDir string) {
	for _, srcDir := range systemThemeDirs() {
		entries, err := os.ReadDir(srcDir)
		if err != nil {
			continue
		}
		for _, entry := range entries {
			if entry.IsDir() || !strings.HasSuffix(entry.Name(), ".json") {
				continue
			}
			dstPath := filepath.Join(dstDir, entry.Name())
			if _, err := os.Stat(dstPath); err == nil {
				continue
			}
			data, err := os.ReadFile(filepath.Join(srcDir, entry.Name()))
			if err != nil {
				continue
			}
			_ = os.WriteFile(dstPath, data, 0o644)
		}
	}
}

func writeJSONAtomic(path string, value any) error {
	dir := filepath.Dir(path)
	if err := os.MkdirAll(dir, 0o755); err != nil {
		return err
	}
	payload, err := json.MarshalIndent(value, "", "  ")
	if err != nil {
		return err
	}
	payload = append(payload, '\n')

	tmp, err := os.CreateTemp(dir, ".nihira-*.tmp")
	if err != nil {
		return err
	}
	tmpName := tmp.Name()
	cleanup := true
	defer func() {
		if cleanup {
			_ = os.Remove(tmpName)
		}
	}()

	if _, err := tmp.Write(payload); err != nil {
		_ = tmp.Close()
		return err
	}
	if err := tmp.Sync(); err != nil {
		_ = tmp.Close()
		return err
	}
	if err := tmp.Close(); err != nil {
		return err
	}
	if err := os.Chmod(tmpName, 0o644); err != nil {
		return err
	}
	if err := os.Rename(tmpName, path); err != nil {
		return err
	}
	cleanup = false
	return nil
}

// NotifyShellReload performs a fast, best-effort IPC ping so Quickshell reloads
// immediately even on filesystems where atomic rename replaces inodes.
func NotifyShellReload() {
	qsBin, err := exec.LookPath("qs")
	if err != nil {
		qsBin, err = exec.LookPath("quickshell")
		if err != nil {
			return
		}
	}
	go func() {
		ctx, cancel := context.WithTimeout(context.Background(), 400*time.Millisecond)
		defer cancel()
		_ = exec.CommandContext(ctx, qsBin, "ipc", "-c", AppName, "call", AppName, "reloadConfig").Run()
	}()
}
