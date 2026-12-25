pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import "../core"

// Built-in wl-clipboard history service.
// Supervises `nihira-shell clip watch` (wl-paste --watch + kernel inotify -> 0% idle CPU),
// caches entries in memory, and filters synchronously in JS with zero subprocess spawns while typing.
Singleton {
    id: root

    property var allEntries: []
    property var entries: []
    property bool loading: true
    property string _query: ""
    property string _lastAllSignature: ""
    property var _actionQueue: []

    readonly property int maxItems: Math.max(20, Math.min(500, Config.launcher.clipboardMaxItems || 100))

    readonly property int unpinnedCount: {
        let count = 0
        for (let i = 0; i < allEntries.length; i++) {
            if (allEntries[i] && !allEntries[i].pinned) count++
        }
        return count
    }

    onMaxItemsChanged: {
        watchRestartTimer.restart()
    }

    function _signatureFor(list) {
        if (!Array.isArray(list) || list.length === 0) return ""
        const parts = []
        for (let i = 0; i < list.length; i++) {
            const e = list[i]
            if (!e) continue
            parts.push((e.id || "") + ":" + (e.kind || "") + ":" + (e.pinned ? "1" : "0"))
        }
        return parts.join("|")
    }

    function _applyFilter() {
        const q = (_query || "").trim().toLowerCase()
        if (q === "") {
            entries = allEntries
            return
        }
        const out = []
        for (let i = 0; i < allEntries.length; i++) {
            const e = allEntries[i]
            if (!e) continue
            if (e.kind === "image") {
                const hay = ("image screenshot " + (e.meta || "")).toLowerCase()
                if (hay.indexOf(q) >= 0) out.push(e)
            } else {
                const hay = ((e.content || "") + "\n" + (e.preview || "") + "\n" + (e.meta || "")).toLowerCase()
                if (hay.indexOf(q) >= 0) out.push(e)
            }
        }
        entries = out
    }

    function _setAllEntries(nextList) {
        const list = Array.isArray(nextList) ? nextList : []
        const sig = _signatureFor(list)
        if (sig !== _lastAllSignature || loading) {
            _lastAllSignature = sig
            allEntries = list
            loading = false
            _applyFilter()
        }
    }

    function _enqueueAction(cmdArgs) {
        _actionQueue.push(cmdArgs)
        _drainQueue()
    }

    function _drainQueue() {
        if (actionProc.running || _actionQueue.length === 0) return
        const nextCmd = _actionQueue.shift()
        actionProc.command = nextCmd
        actionProc.running = true
    }

    Process {
        id: watchProc
        command: ["nihira-shell", "clip", "watch", "--limit", String(root.maxItems)]
        running: true
        stdout: SplitParser {
            onRead: line => {
                const raw = (line || "").trim()
                if (raw === "") return
                try {
                    const parsed = JSON.parse(raw)
                    root._setAllEntries(parsed)
                } catch (e) {
                    console.warn("[nihira-shell] clipboard watch parse error:", e)
                }
            }
        }
        onExited: code => {
            if (code !== 0) {
                watchBackoffTimer.restart()
            }
        }
    }

    Timer {
        id: watchRestartTimer
        interval: 200
        repeat: false
        onTriggered: {
            watchProc.running = false
            watchProc.command = ["nihira-shell", "clip", "watch", "--limit", String(root.maxItems)]
            watchProc.running = true
        }
    }

    Timer {
        id: watchBackoffTimer
        interval: 2000
        repeat: false
        onTriggered: {
            if (!watchProc.running) {
                watchProc.command = ["nihira-shell", "clip", "watch", "--limit", String(root.maxItems)]
                watchProc.running = true
            }
        }
    }

    Process {
        id: actionProc
        onExited: root._drainQueue()
    }

    function setQuery(query) {
        const next = query || ""
        if (next === _query && entries.length === allEntries.length && next === "") return
        _query = next
        _applyFilter()
    }

    // Backwards-compatible aliases (zero subprocess spawns)
    function refresh(query) {
        setQuery(query)
    }

    function refreshNow(query) {
        setQuery(query)
    }

    function selectEntry(entry) {
        if (!entry || !entry.id) return
        _enqueueAction(["nihira-shell", "clip", "select", entry.id])
    }

    function deleteEntry(entry) {
        if (!entry || !entry.id) return
        const next = []
        for (let i = 0; i < allEntries.length; i++) {
            if (allEntries[i] && allEntries[i].id !== entry.id) {
                next.push(allEntries[i])
            }
        }
        _setAllEntries(next)
        _enqueueAction(["nihira-shell", "clip", "delete", entry.id])
    }

    function togglePin(entry) {
        if (!entry || !entry.id) return
        const pinnedList = []
        const unpinnedList = []
        let toggled = null
        for (let i = 0; i < allEntries.length; i++) {
            const cur = allEntries[i]
            if (!cur) continue
            if (cur.id === entry.id) {
                toggled = Object.assign({}, cur, { pinned: !cur.pinned })
            } else if (cur.pinned) {
                pinnedList.push(cur)
            } else {
                unpinnedList.push(cur)
            }
        }
        if (!toggled) return
        if (toggled.pinned) {
            pinnedList.unshift(toggled)
        } else {
            unpinnedList.unshift(toggled)
        }
        _setAllEntries(pinnedList.concat(unpinnedList))
        _enqueueAction(["nihira-shell", "clip", "pin", entry.id])
    }

    function clearUnpinned() {
        const kept = []
        for (let i = 0; i < allEntries.length; i++) {
            if (allEntries[i] && allEntries[i].pinned) {
                kept.push(allEntries[i])
            }
        }
        _setAllEntries(kept)
        _enqueueAction(["nihira-shell", "clip", "clear"])
    }
}
