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
        onPressed: IslandState.toggleMode("launcher")
    }

    GlobalShortcut {
        appid: "nihira-shell"
        name: "clipboard"
        description: "Toggle nihira-shell Clipboard"
        onPressed: IslandState.toggleMode("clipboard")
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
            ThemeService.syncHook(Config.appearance.surfaceMode, "surface")
            IslandState.showOsd("surface", Theme.isGlass ? "Glass Mode" : "Solid Mode", -1, 1400)
        }
    }

    GlobalShortcut {
        appid: "nihira-shell"
        name: "toggleAutoHide"
        description: "Toggle OLED Auto-Hide for the idle island pill"
        onPressed: {
            const next = !Config.island.autoHide
            IslandState.showOsd(
                next ? "autohide-on" : "autohide-off",
                next ? "Auto-Hide On" : "Auto-Hide Off",
                -1,
                1400
            )
            Config.toggleAutoHide()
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
            return IslandState.mode
        }

        function close(): string {
            IslandState.close()
            return IslandState.mode
        }

        function toggleGlass(): string {
            Config.toggleSurfaceMode()
            ThemeService.syncHook(Config.appearance.surfaceMode, "surface")
            IslandState.showOsd("surface", Theme.isGlass ? "Glass Mode" : "Solid Mode", -1, 1400)
            return Config.appearance.surfaceMode
        }

        function toggleAutoHide(): string {
            const next = !Config.island.autoHide
            IslandState.showOsd(
                next ? "autohide-on" : "autohide-off",
                next ? "Auto-Hide On" : "Auto-Hide Off",
                -1,
                1400
            )
            Config.toggleAutoHide()
            return Config.island.autoHide ? "on" : "off"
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

    // Single shared clock & boot time across all connected monitors
    SystemClock {
        id: sysClock
        precision: SystemClock.Minutes
    }

    readonly property string formattedTime: Qt.formatDateTime(
        sysClock.date,
        Config.island.clock24h ? "HH:mm" : "h:mm AP"
    )
    readonly property string formattedDate: Qt.formatDateTime(
        sysClock.date,
        Config.island.dateFormat || "ddd, MMM d"
    )
    readonly property date _bootDate: new Date()
    readonly property string bootTimeText: Qt.formatDateTime(
        _bootDate,
        Config.island.clock24h ? "HH:mm" : "h:mm AP"
    )

    // Single global OSD event router (fires strictly once regardless of connected monitor count)
    property bool _eventsInitialized: false
    property real _lastAudioVol: -1
    property bool _lastAudioMuted: false
    property int _lastWorkspaceId: -1

    Timer {
        id: eventsInitTimer
        interval: 900
        running: true
        repeat: false
        onTriggered: {
            root._lastAudioVol = AudioService.volume
            root._lastAudioMuted = AudioService.muted
            root._lastWorkspaceId = HyprlandService.activeWorkspaceId
            root._eventsInitialized = true
        }
    }

    Connections {
        target: AudioService
        function onVolumeChanged() {
            if (!root._eventsInitialized) return
            if (Math.abs(AudioService.volume - root._lastAudioVol) < 0.005) return
            root._lastAudioVol = AudioService.volume
            if (IslandState.mode === "idle" || IslandState.mode === "hover" || IslandState.mode === "mediaPlayer" || IslandState.mode === "osd") {
                IslandState.showOsd("volume", "", AudioService.volume, 1400)
            }
        }
        function onMutedChanged() {
            if (!root._eventsInitialized) return
            if (AudioService.muted === root._lastAudioMuted) return
            root._lastAudioMuted = AudioService.muted
            if (IslandState.mode === "idle" || IslandState.mode === "hover" || IslandState.mode === "mediaPlayer" || IslandState.mode === "osd") {
                IslandState.showOsd("volume", "", AudioService.volume, 1400)
            }
        }
    }

    Connections {
        target: HyprlandService
        function onActiveWorkspaceIdChanged() {
            if (!root._eventsInitialized) return
            if (HyprlandService.activeWorkspaceId === root._lastWorkspaceId) return
            root._lastWorkspaceId = HyprlandService.activeWorkspaceId
            if (HyprlandService.suppressNextOsd) {
                HyprlandService.suppressNextOsd = false
                return
            }
            if (IslandState.mode === "idle" || IslandState.mode === "hover" || IslandState.mode === "mediaPlayer" || IslandState.mode === "osd") {
                IslandState.showOsd("workspace", String(HyprlandService.activeWorkspaceId), -1, 1200)
            }
        }
    }

    Connections {
        target: MediaService
        function onTrackChanged(trackTitle, trackArtist) {
            if (IslandState.mode === "idle") {
                IslandState.showOsd("media", trackTitle, -1, 2400, trackArtist, MediaService.artUrl)
            }
        }
    }

    Connections {
        target: SystemService
        function onCapsLockToggled(enabled) {
            if (LockState.locked) return
            if (IslandState.mode === "idle" || IslandState.mode === "hover" || IslandState.mode === "mediaPlayer" || IslandState.mode === "osd") {
                IslandState.showOsd(
                    enabled ? "capslock-on" : "capslock-off",
                    enabled ? "Caps Lock On" : "Caps Lock Off",
                    -1,
                    1200
                )
            }
        }
        function onBrightnessChangedExternally(value) {
            if (LockState.locked || !root._eventsInitialized) return
            if (IslandState.mode === "idle" || IslandState.mode === "hover" || IslandState.mode === "mediaPlayer" || IslandState.mode === "osd") {
                IslandState.showOsd("brightness", "", value, 1400)
            }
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
            formattedTime: root.formattedTime
            formattedDate: root.formattedDate
            bootTimeText: root.bootTimeText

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
