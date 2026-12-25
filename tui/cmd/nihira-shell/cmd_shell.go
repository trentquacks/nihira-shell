package main

import (
	"fmt"
	"os"
	"os/exec"
	"strings"
	"syscall"

	tea "github.com/charmbracelet/bubbletea"

	"github.com/wuki/nihira-shell/tui/internal/config"
	"github.com/wuki/nihira-shell/tui/internal/theme"
	"github.com/wuki/nihira-shell/tui/internal/ui"
)

func runSettingsTUI() {
	if err := config.EnsureInit(); err != nil {
		die(err)
	}
	cfg, err := config.Load()
	if err != nil {
		die(err)
	}
	themes, _ := theme.List(config.ThemesDir())
	m := ui.NewModel(cfg, themes)
	p := tea.NewProgram(m, tea.WithAltScreen())
	if _, err := p.Run(); err != nil {
		die(err)
	}
}

func openSettingsWindow() {
	cfg, _ := config.Load()
	termCmd := strings.TrimSpace(cfg.Terminal.Command)
	if termCmd == "" {
		if envTerm := os.Getenv("TERMINAL"); envTerm != "" {
			termCmd = envTerm
		} else {
			termCmd = "kitty"
		}
	}
	floatClass := cfg.Terminal.FloatClass
	if floatClass == "" {
		floatClass = "nihira-shell-tui"
	}

	selfExe, err := os.Executable()
	if err != nil {
		selfExe = "nihira-shell"
	}

	var termArgs []string
	switch filepathBase(termCmd) {
	case "foot":
		termArgs = []string{"--app-id=" + floatClass, selfExe, "settings"}
	case "ghostty":
		termArgs = []string{"--class=" + floatClass, "-e", selfExe, "settings"}
	case "wezterm":
		termArgs = []string{"start", "--class", floatClass, "--", selfExe, "settings"}
	default: // kitty, alacritty, etc.
		termArgs = []string{"--class", floatClass, "-e", selfExe, "settings"}
	}

	cmd := exec.Command(termCmd, termArgs...)
	cmd.SysProcAttr = &syscall.SysProcAttr{Setsid: true}
	if err := cmd.Start(); err != nil {
		die(fmt.Errorf("launch terminal %q: %w", termCmd, err))
	}
}

func findQuickshell() string {
	if p, err := exec.LookPath("qs"); err == nil {
		return p
	}
	if p, err := exec.LookPath("quickshell"); err == nil {
		return p
	}
	die(fmt.Errorf("quickshell (`qs`) not found in PATH — install with: sudo pacman -S quickshell"))
	return ""
}

func runShell(restart bool) {
	if err := config.EnsureInit(); err != nil {
		die(err)
	}
	if restart {
		stopShell()
	}
	qs := findQuickshell()
	cmd := exec.Command(qs, "-c", config.AppName)
	cmd.Stdout = os.Stdout
	cmd.Stderr = os.Stderr
	if err := cmd.Run(); err != nil {
		die(err)
	}
}

func stopShell() {
	_ = exec.Command("pkill", "-f", "qs -c "+config.AppName).Run()
	_ = exec.Command("pkill", "-f", "quickshell -c "+config.AppName).Run()
}

func runIPC(args []string) {
	if len(args) == 0 {
		die(fmt.Errorf("usage: nihira-shell ipc <function> [args...]"))
	}
	qs := findQuickshell()
	callArgs := append([]string{"ipc", "-c", config.AppName, "call", config.AppName}, args...)
	cmd := exec.Command(qs, callArgs...)
	cmd.Stdout = os.Stdout
	cmd.Stderr = os.Stderr
	if err := cmd.Run(); err != nil {
		die(err)
	}
}

func runReset(args []string) {
	resetAll := false
	for _, a := range args {
		if a == "--all" {
			resetAll = true
		}
	}
	if err := config.Save(config.Default()); err != nil {
		die(err)
	}
	if resetAll {
		if err := config.SaveState(config.DefaultState()); err != nil {
			die(err)
		}
	}
	config.NotifyShellReload()
	if resetAll {
		fmt.Println("Reset config.json and state.json to defaults.")
	} else {
		fmt.Println("Reset config.json to defaults.")
	}
}
