pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import "../core"

Singleton {
    id: root

    property var themes: []
    property bool loading: false
    property string _buf: ""
    property string _lastSignature: ""

    Component.onCompleted: refresh()

    function _signatureFor(list) {
        const parts = []
        for (let i = 0; i < list.length; i++) {
            const t = list[i]
            if (!t) continue
            parts.push([
                t.id || "",
                t.name || "",
                t.lastWallpaper || "",
                (t.swatches || []).join(","),
                t.colors ? (t.colors.accent || "") : ""
            ].join("|"))
        }
        return parts.join("\n")
    }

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
            if (code !== 0 || raw === "") return
            try {
                const parsed = JSON.parse(raw)
                if (Array.isArray(parsed)) {
                    // Only replace the array when theme metadata actually changed so existing
                    // ThemeSwitcher delegates stay alive with zero unnecessary QML re-incubation.
                    const sig = root._signatureFor(parsed)
                    if (sig !== root._lastSignature) {
                        root._lastSignature = sig
                        root.themes = parsed
                    }
                }
            } catch (e) {
                console.warn("[nihira-shell] theme list parse error:", e)
            }
        }
    }

    Process {
        id: applyProc
        // `nihira-shell theme set` already writes config.json (watched by FileView) and sends
        // IPC reloadConfig — avoid firing duplicate concurrent reloads or rebuilding ThemeSwitcher
        // delegates while the overlay is closing.
    }

    Process {
        id: syncProc
    }

    function refresh() {
        _buf = ""
        loading = true
        listProc.running = false
        listProc.command = ["nihira-shell", "theme", "list", "--json"]
        listProc.running = true
    }

    function applyTheme(themeId) {
        if (!themeId) return
        applyProc.running = false
        applyProc.command = ["nihira-shell", "theme", "set", themeId]
        applyProc.running = true
    }

    function syncHook(surfaceOverride, trigger) {
        if (!Config.hooks || (Config.hooks.onThemeChange || "").trim() === "") return
        const args = ["nihira-shell", "theme", "sync"]
        if (surfaceOverride === "solid" || surfaceOverride === "glass") {
            args.push("--surface", surfaceOverride)
        }
        if (trigger && trigger !== "") {
            args.push("--trigger", trigger)
        }
        syncProc.running = false
        syncProc.command = args
        syncProc.running = true
    }
}
