package main

import (
	"fmt"
	"os"
	"strings"

	"github.com/wuki/nihira-shell/tui/internal/config"
)

const version = "0.1.0-m1"

func main() {
	args := os.Args[1:]
	if len(args) == 0 {
		runSettingsTUI()
		return
	}

	switch args[0] {
	case "settings", "config", "tui":
		runSettingsTUI()
	case "open-settings":
		openSettingsWindow()
	case "init":
		if err := config.EnsureInit(); err != nil {
			die(err)
		}
		fmt.Println("Initialized config at", config.ConfigDir())
	case "reset":
		runReset(args[1:])
	case "run", "start":
		runShell(false)
	case "reload", "restart":
		runShell(true)
	case "stop":
		stopShell()
	case "ipc":
		runIPC(args[1:])
	case "theme":
		runThemeCmd(args[1:])
	case "wallpaper":
		runWallpaperCmd(args[1:])
	case "clip":
		runClip(args[1:])
	case "audio-fft":
		runAudioFFT(args[1:])
	case "capslock-watch":
		runCapsLockWatch()
	case "brightness-watch":
		runBrightnessWatch()
	case "brightness":
		runBrightnessCmd(args[1:])
	case "doctor":
		runDoctor(args[1:])
	case "version", "-v", "--version":
		fmt.Println("nihira-shell", version)
	case "help", "-h", "--help":
		printUsage()
	default:
		fmt.Fprintf(os.Stderr, "Unknown command: %s\n\n", args[0])
		printUsage()
		os.Exit(1)
	}
}

func printUsage() {
	fmt.Print(`nihira-shell — CLI & Bubble Tea TUI configurator for nihira-shell

Usage:
  nihira-shell                              Open the interactive TUI configurator
  nihira-shell settings                     Open the interactive TUI configurator
  nihira-shell open-settings                Launch the TUI inside a floating terminal window
  nihira-shell init                         Create default ~/.config/nihira-shell config files
  nihira-shell reset [--all]                Reset config.json (or + state.json) to defaults
  nihira-shell run                          Start the Quickshell Dynamic Island
  nihira-shell reload                       Restart the Quickshell Dynamic Island
  nihira-shell stop                         Stop the running Dynamic Island
  nihira-shell ipc <fn> [args...]           Send an IPC call to the running shell
  nihira-shell theme list [--json]          List available themes
  nihira-shell theme set <id|wallpaper>     Switch theme live (overrides wallpaper accent)
  nihira-shell theme sync [--trigger <why>] Run onThemeChange hook for current theme & surface
  nihira-shell theme link-wallpaper on|off  Toggle restoring wallpaper on theme switch
  nihira-shell theme extract <img>          Extract dominant accent color from a wallpaper
  nihira-shell wallpaper list|set           List/apply wallpapers from standalone folder
  nihira-shell brightness [up|down|set|get] Adjust display brightness + trigger OSD
  nihira-shell clip watch|list|select|pin|clear Built-in wl-clipboard history
  nihira-shell doctor [--lua|--conf]        Check dependencies & print Hyprland snippets
  nihira-shell version                      Show version
`)
}

func filepathBase(p string) string {
	idx := strings.LastIndex(p, "/")
	if idx >= 0 {
		return p[idx+1:]
	}
	return p
}

func die(err error) {
	fmt.Fprintln(os.Stderr, "error:", err)
	os.Exit(1)
}
