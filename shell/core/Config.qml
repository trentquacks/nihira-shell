pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    readonly property string homeDir: Quickshell.env("HOME")
    readonly property string xdgConfigHome: Quickshell.env("XDG_CONFIG_HOME") || (homeDir + "/.config")
    readonly property string configDir: xdgConfigHome + "/nihira-shell"
    readonly property string configPath: configDir + "/config.json"
    readonly property string statePath: configDir + "/state.json"
    readonly property string themesDir: configDir + "/themes"

    readonly property alias appearance: configAdapter.appearance
    readonly property alias motion: configAdapter.motion
    readonly property alias island: configAdapter.island
    readonly property alias media: configAdapter.media
    readonly property alias controlCenter: configAdapter.controlCenter
    readonly property alias launcher: configAdapter.launcher
    readonly property alias notifications: configAdapter.notifications
    readonly property alias wallpaper: configAdapter.wallpaper
    readonly property alias terminal: configAdapter.terminal
    readonly property alias hooks: configAdapter.hooks
    readonly property alias state: stateAdapter

    signal configReloaded()

    function reloadAll() {
        configFile.reload()
        stateFile.reload()
        root.configReloaded()
    }

    function toggleSurfaceMode() {
        configAdapter.appearance.surfaceMode =
            (configAdapter.appearance.surfaceMode === "glass") ? "solid" : "glass"
    }

    function toggleAutoHide() {
        configAdapter.island.autoHide = !configAdapter.island.autoHide
    }

    function setTheme(themeId) {
        if (themeId && themeId !== configAdapter.appearance.theme) {
            configAdapter.appearance.theme = themeId
        }
    }

    Timer {
        id: configSaveTimer
        interval: 25
        repeat: false
        onTriggered: configFile.writeAdapter()
    }

    FileView {
        id: configFile
        path: root.configPath
        watchChanges: true
        blockLoading: true
        atomicWrites: true

        onFileChanged: {
            this.reload()
            root.configReloaded()
        }

        onAdapterUpdated: {
            configSaveTimer.restart()
        }

        onLoadFailed: err => {
            console.info("[nihira-shell] Using default config (load info:", err, ")")
        }

        JsonAdapter {
            id: configAdapter

            property int version: 1

            property JsonObject appearance: JsonObject {
                property string theme: "tokyo-night-moon"
                property string surfaceMode: "solid"
                property real glassOpacity: 0.78
                property bool accentFromWallpaper: false
                property string accentOverride: ""
                property string displayFont: "SF Pro Rounded"
                property string bodyFont: "SF Pro Rounded"
                property string monoFont: "JetBrainsMono Nerd Font"
                property int fontSize: 14
                property int radiusMedium: 16
                property int radiusPill: 22
                property int borderWidth: 1
            }

            property JsonObject motion: JsonObject {
                property bool enabled: true
                property real speed: 1.0
                property int hoverExpandDelayMs: 60
                property int hoverCollapseDelayMs: 220
            }

            property JsonObject island: JsonObject {
                property int topMargin: 8
                property bool autoHide: false
                property int autoHideDelayMs: 0
                property bool reserveSpace: false
                property int reserveGap: 8
                property string monitorMode: "focused"
                property string scrollAction: "volume"
                property bool clock24h: true
                property string dateFormat: "ddd, MMM d"
                property string lockBackend: "builtin"

                property JsonObject idleIndicators: JsonObject {
                    property bool mediaDot: true
                    property bool dndDot: true
                    property bool notificationDot: true
                }
            }

            property JsonObject media: JsonObject {
                property string visualizerStyle: "orbs"
                property string hoverVisualizer: "waves"
                property string paletteSource: "album"
                property real orbSensitivity: 0.38
                property real orbDecay: 1.80
                property real visualizerIntensity: 0.78
            }

            property JsonObject controlCenter: JsonObject {
                property int nightLightTemp: 4000
                property string showBattery: "auto"
                property string showBrightness: "auto"
            }

            property JsonObject launcher: JsonObject {
                property int maxResults: 7
                property int clipboardMaxItems: 100
            }

            property JsonObject notifications: JsonObject {
                property int timeoutMs: 5000
            }

            property JsonObject wallpaper: JsonObject {
                property string backend: "auto"
                property string directory: "~/.config/nihira-shell/wallpapers"
                property string transition: "grow"
                property string layout: "horizontal"
                property bool linkToTheme: false
            }

            property JsonObject terminal: JsonObject {
                property string command: "kitty"
                property string floatClass: "nihira-shell-tui"
            }

            property JsonObject hooks: JsonObject {
                property string onThemeChange: ""
            }
        }
    }

    FileView {
        id: stateFile
        path: root.statePath
        watchChanges: true
        blockLoading: true
        atomicWrites: true

        onFileChanged: {
            this.reload()
        }

        onAdapterUpdated: {
            this.writeAdapter()
        }

        onLoadFailed: err => {
            console.info("[nihira-shell] Using default runtime state (load info:", err, ")")
        }

        JsonAdapter {
            id: stateAdapter

            property bool dnd: false
            property bool nightLight: false
            property string extractedAccent: ""
            property var lastWallpapers: ({})
            property var appFrecency: ({})
        }
    }
}
