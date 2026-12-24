pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import "../core"

Singleton {
    id: root

    property var entries: []
    property bool loading: false
    property string _lastQuery: ""
    property string _buf: ""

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
                root.entries = []
                return
            }
            try {
                const parsed = JSON.parse(raw)
                root.entries = Array.isArray(parsed) ? parsed : []
            } catch (e) {
                console.warn("[nihira-shell] clipboard parse error:", e)
                root.entries = []
            }
        }
    }

    Process {
        id: actionProc
    }

    Timer {
        id: searchDebounce
        interval: 45
        repeat: false
        onTriggered: root._fetch(root._lastQuery)
    }

    function refresh(query) {
        _lastQuery = (query || "").trim()
        searchDebounce.restart()
    }

    function _fetch(query) {
        _buf = ""
        loading = true
        listProc.running = false
        const backend = Config.launcher.clipboardBackend || "auto"
        const args = ["nihira-shell", "clip", "list", "--backend", backend, "--limit", "40"]
        if (query !== "") {
            args.push("--query")
            args.push(query)
        }
        listProc.command = args
        listProc.running = true
    }

    function selectEntry(entry) {
        if (!entry || !entry.id || !entry.backend) return
        actionProc.running = false
        actionProc.command = ["nihira-shell", "clip", "select", entry.backend, entry.id]
        actionProc.running = true
    }

    function deleteEntry(entry) {
        if (!entry || !entry.id || !entry.backend) return
        actionProc.running = false
        actionProc.command = ["nihira-shell", "clip", "delete", entry.backend, entry.id]
        actionProc.running = true
        // Optimistically remove from list immediately for snappy feel
        const next = []
        for (let i = 0; i < entries.length; i++) {
            if (entries[i].id !== entry.id) next.push(entries[i])
        }
        entries = next
    }
}
