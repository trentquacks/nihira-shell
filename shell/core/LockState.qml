pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// Coordinates session locking (builtin Quickshell WlSessionLock vs external hyprlock),
// active wallpaper + cached Go frosted-glass backdrop resolution, and power actions.
Singleton {
    id: root

    property bool locked: false
    property string wallpaperUrl: ""
    property string frostedPatchUrl: ""
    property string _lastFrostKey: ""

    readonly property string stateWallpaper: {
        const map = Config.state.lastWallpapers || ({})
        return map["_current"] || map[Config.appearance.theme] || ""
    }

    onStateWallpaperChanged: {
        _lastFrostKey = ""
        syncWallpaper()
    }

    Component.onCompleted: syncWallpaper()

    function _toFileUrl(p) {
        const s = (p || "").trim()
        if (!s) return ""
        if (s.startsWith("file://")) return s
        if (s.startsWith("~/")) return "file://" + Config.homeDir + s.slice(1)
        return "file://" + s
    }

    function syncWallpaper() {
        if (stateWallpaper) {
            wallpaperUrl = _toFileUrl(stateWallpaper)
        }
        wpQueryProc.running = false
        wpQueryProc.running = true
    }

    function prewarmFrost() {
        if (wallpaperUrl && _lastFrostKey === "") {
            requestFrostedPatch(1920, 1080, 1080, 460)
        }
    }

    function requestFrostedPatch(monW, monH, boxW, boxH) {
        const mw = Math.max(320, Math.round(monW || 1920))
        const mh = Math.max(240, Math.round(monH || 1080))
        const bw = Math.max(200, Math.round(boxW || 960))
        const bh = Math.max(120, Math.round(boxH || 360))
        const key = wallpaperUrl + "|" + mw + "x" + mh + "|" + bw + "x" + bh
        if (key === _lastFrostKey && frostedPatchUrl !== "") return
        _lastFrostKey = key
        frostProc.running = false
        frostProc.command = ["nihira-shell", "wallpaper", "frost", String(mw), String(mh), String(bw), String(bh)]
        frostProc.running = true
    }

    function lock() {
        if (locked) return
        IslandState.close()
        const backend = Config.island.lockBackend || "builtin"
        if (backend === "hyprlock") {
            hyprlockProc.running = false
            hyprlockProc.running = true
            return
        }
        syncWallpaper()
        locked = true
    }

    function unlockNow() {
        locked = false
    }

    function runPowerAction(actionId) {
        IslandState.close()
        switch (actionId) {
        case "lock":
            lock()
            break
        case "suspend":
            powerProc.running = false
            powerProc.command = ["systemctl", "suspend"]
            powerProc.running = true
            break
        case "logout":
            powerProc.running = false
            powerProc.command = [
                "sh", "-c",
                'if command -v hyprshutdown >/dev/null 2>&1; then hyprshutdown -t "Logging out..."; else loginctl terminate-session "$XDG_SESSION_ID"; fi'
            ]
            powerProc.running = true
            break
        case "reboot":
            powerProc.running = false
            powerProc.command = ["systemctl", "reboot"]
            powerProc.running = true
            break
        case "shutdown":
            powerProc.running = false
            powerProc.command = ["systemctl", "poweroff"]
            powerProc.running = true
            break
        }
    }

    Process {
        id: wpQueryProc
        command: ["nihira-shell", "wallpaper", "current"]
        stdout: StdioCollector {
            onStreamFinished: {
                const p = (text || "").trim()
                if (p) {
                    const nextUrl = root._toFileUrl(p)
                    if (nextUrl !== root.wallpaperUrl) {
                        root.wallpaperUrl = nextUrl
                        root._lastFrostKey = ""
                    }
                    root.prewarmFrost()
                }
            }
        }
    }

    Process {
        id: frostProc
        stdout: StdioCollector {
            onStreamFinished: {
                const p = (text || "").trim()
                if (p) {
                    root.frostedPatchUrl = root._toFileUrl(p)
                }
            }
        }
    }

    Process {
        id: hyprlockProc
        command: ["hyprlock"]
    }

    Process {
        id: powerProc
    }
}
