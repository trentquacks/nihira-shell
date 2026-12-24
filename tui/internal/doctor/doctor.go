package doctor

import (
	"fmt"
	"os"
	"os/exec"
	"strings"
)

type Status string

const (
	StatusOK   Status = "ok"
	StatusWarn Status = "warn"
	StatusMiss Status = "missing"
)

type Check struct {
	Category string
	Name     string
	Status   Status
	Detail   string
}

func RunAll() []Check {
	var checks []Check

	// Core runtime
	qsPath, qsErr := lookFirst("qs", "quickshell")
	if qsErr == nil {
		ver := cmdFirstLine(qsPath, "--version")
		if ver == "" {
			ver = qsPath
		}
		checks = append(checks, Check{"Core", "Quickshell (0.3+)", StatusOK, ver})
	} else {
		checks = append(checks, Check{"Core", "Quickshell (0.3+)", StatusMiss, "Install via: sudo pacman -S quickshell"})
	}

	if _, err := exec.LookPath("hyprctl"); err == nil {
		sig := os.Getenv("HYPRLAND_INSTANCE_SIGNATURE")
		detail := "installed"
		if sig != "" {
			detail = "active Hyprland session"
		}
		checks = append(checks, Check{"Core", "Hyprland", StatusOK, detail})
	} else {
		checks = append(checks, Check{"Core", "Hyprland", StatusMiss, "hyprctl not found in PATH"})
	}

	// Typography
	fcList := ""
	if _, err := exec.LookPath("fc-list"); err == nil {
		out, _ := exec.Command("fc-list", ":", "family").Output()
		fcList = strings.ToLower(string(out))
	}
	if strings.Contains(fcList, "sf pro rounded") {
		checks = append(checks, Check{"Fonts", "SF Pro Rounded", StatusOK, "installed"})
	} else if strings.Contains(fcList, "sf pro") {
		checks = append(checks, Check{"Fonts", "SF Pro Rounded", StatusOK, "SF Pro installed"})
	} else if strings.Contains(fcList, "inter") {
		checks = append(checks, Check{"Fonts", "SF Pro Rounded", StatusWarn, "not installed (falling back to Inter; install otf-apple-sf-pro for SF Pro Rounded)"})
	} else {
		checks = append(checks, Check{"Fonts", "SF Pro Rounded", StatusWarn, "not installed (install SF Pro Rounded or Inter)"})
	}

	if strings.Contains(fcList, "jetbrainsmono") || strings.Contains(fcList, "space mono") {
		checks = append(checks, Check{"Fonts", "Monospace Nerd Font", StatusOK, "installed"})
	} else {
		checks = append(checks, Check{"Fonts", "Monospace Nerd Font", StatusWarn, "install ttf-jetbrains-mono-nerd"})
	}

	// Optional backends (auto-detected)
	checks = append(checks, checkAny("Media / Display", "Wallpaper daemon", []string{"awww", "swww", "hyprpaper"}, "optional: install awww or swww"))
	checks = append(checks, checkAny("Media / Display", "Night Light", []string{"hyprsunset"}, "optional: install hyprsunset"))
	checks = append(checks, checkAny("Media / Display", "Brightness (laptop/DDC)", []string{"brightnessctl", "ddcutil"}, "desktop OK (slider auto-hides if absent)"))
	checks = append(checks, checkAny("System", "Network / Bluetooth", []string{"nmcli", "bluetoothctl"}, "optional: networkmanager / bluez-utils"))
	checks = append(checks, checkAny("Launcher", "Calculator", []string{"qalc"}, "using built-in Go calc (install libqalculate for currencies/extra units)"))
	checks = append(checks, checkAny("Launcher", "Clipboard", []string{"cliphist", "clipse"}, "optional: install cliphist or clipse"))

	// Hardware capability probe
	if hasEntries("/sys/class/power_supply") {
		checks = append(checks, Check{"Hardware", "Battery", StatusOK, "power supply detected (shown automatically)"})
	} else {
		checks = append(checks, Check{"Hardware", "Battery", StatusOK, "desktop mode (battery badge auto-hidden)"})
	}

	// Conflicting notification daemons
	for _, daemon := range []string{"wayle", "dunst", "mako", "swaync"} {
		if err := exec.Command("pgrep", "-x", daemon).Run(); err == nil {
			checks = append(checks, Check{"Session", "Running shell/daemon: " + daemon, StatusWarn, "currently active (safe while testing; stop before switching to nihira-shell notifications)"})
		}
	}

	return checks
}

func HyprlandLuaSnippet() string {
	return `-- nihira-shell (add to ~/.config/hypr/hyprland.lua)
-- Autostart (when ready to make it your primary shell):
-- hl.exec_cmd("nihira-shell run")

-- Floating window rule for the Go Bubble Tea TUI configurator
hl.window_rule({
    name   = "nihira-shell-tui-float",
    match  = { class = "^(nihira-shell-tui)$" },
    float  = true,
    size   = { 960, 640 },
    center = true,
})

-- Glass-mode blur for the Dynamic Island layer
hl.layer_rule({
    name         = "nihira-shell-island-blur",
    match        = { namespace = "^(nihira-shell-island)$" },
    blur         = true,
    blur_popups  = true,
    xray         = true,
    ignore_alpha = 0.72,
})

-- GlobalShortcuts (zero-latency native Hyprland protocol)
hl.bind("SUPER + COMMA",         hl.dsp.global("nihira-shell:settings"))
hl.bind("SUPER + SHIFT + A",     hl.dsp.global("nihira-shell:controlcenter"))
hl.bind("SUPER + SHIFT + M",     hl.dsp.global("nihira-shell:media"))
hl.bind("SUPER + SHIFT + P",     hl.dsp.global("nihira-shell:launcher"))
hl.bind("SUPER + SHIFT + C",     hl.dsp.global("nihira-shell:calc"))
hl.bind("SUPER + SHIFT + T",     hl.dsp.global("nihira-shell:theme"))
hl.bind("SUPER + SHIFT + W",     hl.dsp.global("nihira-shell:wallpaper"))
hl.bind("SUPER + SHIFT + G",     hl.dsp.global("nihira-shell:toggleGlass"))
hl.bind("SUPER + L",             hl.dsp.global("nihira-shell:lock"))
hl.bind("CTRL + ALT + DELETE",   hl.dsp.global("nihira-shell:power"))`
}

func HyprlandConfSnippet() string {
	return `# nihira-shell (for classic ~/.config/hypr/hyprland.conf)
# exec-once = nihira-shell run

windowrulev2 = float, class:^(nihira-shell-tui)$
windowrulev2 = size 960 640, class:^(nihira-shell-tui)$
windowrulev2 = center, class:^(nihira-shell-tui)$

layerrule = blur, nihira-shell-island
layerrule = ignorealpha 0.72, nihira-shell-island

bind = SUPER, COMMA, global, nihira-shell:settings
bind = SUPER SHIFT, A, global, nihira-shell:controlcenter
bind = SUPER SHIFT, M, global, nihira-shell:media
bind = SUPER SHIFT, P, global, nihira-shell:launcher
bind = SUPER SHIFT, C, global, nihira-shell:calc
bind = SUPER SHIFT, T, global, nihira-shell:theme
bind = SUPER SHIFT, W, global, nihira-shell:wallpaper
bind = SUPER SHIFT, G, global, nihira-shell:toggleGlass
bind = SUPER, L, global, nihira-shell:lock
bind = CTRL ALT, DELETE, global, nihira-shell:power`
}

func lookFirst(bins ...string) (string, error) {
	for _, b := range bins {
		if p, err := exec.LookPath(b); err == nil {
			return p, nil
		}
	}
	return "", fmt.Errorf("not found")
}

func cmdFirstLine(bin string, args ...string) string {
	out, err := exec.Command(bin, args...).CombinedOutput()
	if err != nil && len(out) == 0 {
		return ""
	}
	lines := strings.Split(strings.TrimSpace(string(out)), "\n")
	if len(lines) == 0 {
		return ""
	}
	return strings.TrimSpace(lines[0])
}

func checkAny(category, label string, bins []string, fallbackMsg string) Check {
	var found []string
	for _, b := range bins {
		if _, err := exec.LookPath(b); err == nil {
			found = append(found, b)
		}
	}
	if len(found) > 0 {
		return Check{category, label, StatusOK, strings.Join(found, ", ")}
	}
	return Check{category, label, StatusWarn, fallbackMsg}
}

func hasEntries(dir string) bool {
	entries, err := os.ReadDir(dir)
	return err == nil && len(entries) > 0
}
