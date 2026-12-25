pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import "../core"

Singleton {
    id: root

    property var wallpapers: []
    property bool loading: false
    property string _buf: ""
    property string _lastRaw: ""

    Component.onCompleted: refresh()

    Process {
        id: listProc
        stdout: SplitParser {
            onRead: line => {
                root._buf += line
            }
        }
        onExited: code => {
            const raw = root._buf.trim()
            root._buf = ""
            root.loading = false
            if (code !== 0 || raw === "") {
                if (root._lastRaw !== "[]") {
                    root._lastRaw = "[]"
                    root.wallpapers = []
                }
                return
            }
            // Avoid replacing the PathView model array if nothing changed on disk
            if (raw === root._lastRaw) return
            try {
                const parsed = JSON.parse(raw)
                root._lastRaw = raw
                root.wallpapers = Array.isArray(parsed) ? parsed : []
            } catch (e) {
                console.warn("[nihira-shell] wallpaper list parse error:", e)
            }
        }
    }

    Process {
        id: applyProc
        onExited: code => {
            if (code === 0) {
                // Let awww/swww complete its transition smoothly before refreshing thumbnail metadata
                postApplyRefresh.restart()
            }
        }
    }

    Timer {
        id: postApplyRefresh
        interval: 950
        repeat: false
        onTriggered: root.refresh()
    }

    Process {
        id: openDirProc
    }

    function refresh() {
        _buf = ""
        loading = true
        listProc.running = false
        listProc.command = ["nihira-shell", "wallpaper", "list", "--json"]
        listProc.running = true
    }

    function applyWallpaper(path) {
        if (!path) return
        applyProc.running = false
        applyProc.command = ["nihira-shell", "wallpaper", "set", path]
        applyProc.running = true
    }

    function openFolder() {
        openDirProc.running = false
        openDirProc.command = ["nihira-shell", "wallpaper", "open-dir"]
        openDirProc.running = true
    }
}
