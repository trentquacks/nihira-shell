pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// Coordinates session locking (builtin Quickshell WlSessionLock vs external hyprlock),
// active wallpaper + cached Go frosted-glass backdrop resolution, and power actions.
Singleton {
    id: root

    property bool locked: false
    property bool unlocking: false
    property string wallpaperUrl: ""
    property string frostedPatchUrl: ""
    property string _lastFrostKey: ""
    property int _lastMonW: 0
    property int _lastMonH: 0
    property int _lastBoxW: 0
    property int _lastBoxH: 0

    readonly property string stateWallpaper: {
        const map = Config.state.lastWallpapers || ({})
        return map["_current"] || map[Config.appearance.theme] || ""
    }

    onStateWallpaperChanged: {
        _lastFrostKey = ""
        if (stateWallpaper) {
            wallpaperUrl = _toFileUrl(stateWallpaper)
        }
        // Defer background frost blur until after awww finishes its 0.85s wallpaper transition
        if (!locked) {
            frostDelayTimer.restart()
        } else {
            syncWallpaper()
        }
    }

    Timer {
        id: frostDelayTimer
        interval: 1000
        repeat: false
        onTriggered: root.prewarmFrost()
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
        if (!wallpaperUrl || _lastFrostKey !== "") return
        let mw = _lastMonW
        let mh = _lastMonH
        if (mw <= 0 || mh <= 0) {
            const screens = Quickshell.screens
            const scr = (screens && screens.length > 0) ? screens[0] : null
            mw = scr ? Math.round(scr.width) : 1920
            mh = scr ? Math.round(scr.height) : 1080
        }
        const bw = _lastBoxW > 0 ? _lastBoxW : Math.min(mw, Math.max(420, Math.round(mw * 0.56)))
        const bh = _lastBoxH > 0 ? _lastBoxH : Math.min(mh, Math.max(260, Math.round(mh * 0.43)))
        requestFrostedPatch(mw, mh, bw, bh)
    }

    function requestFrostedPatch(monW, monH, boxW, boxH) {
        const mw = Math.max(320, Math.round(monW || 1920))
        const mh = Math.max(240, Math.round(monH || 1080))
        const bw = Math.max(200, Math.round(boxW || 960))
        const bh = Math.max(120, Math.round(boxH || 360))
        _lastMonW = mw
        _lastMonH = mh
        _lastBoxW = bw
        _lastBoxH = bh
        const key = wallpaperUrl + "|" + mw + "x" + mh + "|" + bw + "x" + bh
        if (key === _lastFrostKey && frostedPatchUrl !== "") return
        _lastFrostKey = key
        frostProc.running = false
        frostProc.command = ["nihira-shell", "wallpaper", "frost", String(mw), String(mh), String(bw), String(bh)]
        frostProc.running = true
    }

    function lock() {
        if (locked) return
        unlocking = false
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
        unlocking = false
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
