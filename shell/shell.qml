//@ pragma UseQApplication
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import "core"
import "services"
import "island"
import "lockscreen"

ShellRoot {
    id: root

    // Spawns the Go Bubble Tea TUI inside a floating terminal window
    Process {
        id: tuiLauncher
        command: ["nihira-shell", "open-settings"]
    }

    function openTuiSettings() {
        IslandState.close()
        tuiLauncher.running = false
        tuiLauncher.running = true
    }

    // Native Hyprland GlobalShortcuts (zero-latency via hyprland.lua: hl.dsp.global("nihira-shell:<name>"))
    GlobalShortcut {
        appid: "nihira-shell"
        name: "controlcenter"
        description: "Toggle nihira-shell Control Center"
        onPressed: IslandState.toggleMode("controlCenter")
    }

    GlobalShortcut {
        appid: "nihira-shell"
        name: "media"
        description: "Toggle nihira-shell Expanded Media Player"
        onPressed: IslandState.toggleMode("mediaPlayer")
    }

    GlobalShortcut {
        appid: "nihira-shell"
        name: "launcher"
        description: "Toggle nihira-shell App Launcher"
        onPressed: IslandState.openLauncher("apps")
    }

    GlobalShortcut {
        appid: "nihira-shell"
        name: "calc"
        description: "Toggle nihira-shell Calculator"
        onPressed: IslandState.openLauncher("calc")
    }

    GlobalShortcut {
        appid: "nihira-shell"
        name: "clipboard"
        description: "Toggle nihira-shell Clipboard"
        onPressed: IslandState.openLauncher("clipboard")
    }

    GlobalShortcut {
        appid: "nihira-shell"
        name: "theme"
        description: "Toggle nihira-shell Theme Switcher"
        onPressed: IslandState.toggleMode("themePicker")
    }

    GlobalShortcut {
        appid: "nihira-shell"
        name: "wallpaper"
        description: "Toggle nihira-shell Wallpaper Picker"
        onPressed: IslandState.toggleMode("wallpaperPicker")
    }

    GlobalShortcut {
        appid: "nihira-shell"
        name: "power"
        description: "Toggle nihira-shell Power Menu"
        onPressed: IslandState.toggleMode("powerMenu")
    }

    GlobalShortcut {
        appid: "nihira-shell"
        name: "lock"
        description: "Lock session with nihira-shell"
        onPressed: LockState.lock()
    }

    GlobalShortcut {
        appid: "nihira-shell"
        name: "settings"
        description: "Open nihira-shell TUI Configurator"
        onPressed: root.openTuiSettings()
    }

    GlobalShortcut {
        appid: "nihira-shell"
        name: "nightlight"
        description: "Toggle Night Light (hyprsunset)"
        onPressed: {
            SystemService.toggleNightLight()
            IslandState.showOsd("nightlight", SystemService.nightLightActive ? ("Night Light " + SystemService.nightLightTemp + "K") : "Night Light Off", -1, 1500)
        }
    }

    GlobalShortcut {
        appid: "nihira-shell"
        name: "toggleGlass"
        description: "Toggle Solid / Glass surface mode"
        onPressed: {
            Config.toggleSurfaceMode()
            IslandState.showOsd("surface", Theme.isGlass ? "Glass Mode" : "Solid Mode", -1, 1400)
        }
    }

    // CLI / IPC bridge (callable via `nihira-shell ipc <fn> ...` or `qs ipc -c nihira-shell call nihira-shell <fn>`)
    IpcHandler {
        target: "nihira-shell"

        function ping(): string {
            return "pong:" + IslandState.mode + ":" + Theme.themeId
        }

        function reloadConfig(): string {
            Config.reloadAll()
            return "reloaded"
        }

        function toggle(modeName: string): string {
            IslandState.toggleMode(modeName)
            return IslandState.mode
        }

        function openLauncher(submode: string): string {
            IslandState.openLauncher(submode)
            return IslandState.mode + ":" + IslandState.launcherSubmode
        }

        function close(): string {
            IslandState.close()
            return IslandState.mode
        }

        function toggleGlass(): string {
            Config.toggleSurfaceMode()
            IslandState.showOsd("surface", Theme.isGlass ? "Glass Mode" : "Solid Mode", -1, 1400)
            return Config.appearance.surfaceMode
        }

        function osd(type: string, text: string, value: real): string {
            IslandState.showOsd(type, text, value, 1600)
            return "ok"
        }

        function notify(summary: string, body: string, appName: string): string {
            NotificationService.pushPreview(summary, body, appName, false)
            return "notified"
        }

        function notifyCritical(summary: string, body: string, appName: string): string {
            NotificationService.pushPreview(summary, body, appName, true)
            return "notified-critical"
        }

        function clearNotifications(): string {
            NotificationService.clearAll()
            return "cleared"
        }

        function settings(): string {
            root.openTuiSettings()
            return "opened"
        }

        function lock(): string {
            LockState.lock()
            return "locked"
        }

        function power(): string {
            IslandState.toggleMode("powerMenu")
            return IslandState.mode
        }
    }

    // Native WlSessionLock + PAM frosted-glass Lock Screen
    LockScreen {}

    // Render the Dynamic Island across connected screens (respecting monitorMode)
    Variants {
        model: Quickshell.screens

        IslandWindow {
            required property var modelData
            targetScreen: modelData

            visible: {
                const mode = Config.island.monitorMode || "focused"
                if (mode === "all") return true
                if (mode === "focused") {
                    const focused = Hyprland.focusedMonitor
                    return !focused || focused.name === modelData.name
                }
                return modelData.name === mode
            }

            onOpenSettingsRequested: root.openTuiSettings()
        }
    }
}
