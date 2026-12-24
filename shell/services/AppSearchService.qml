pragma Singleton

import QtQuick
import Quickshell
import "../core"

Singleton {
    id: root

    readonly property var allEntries: DesktopEntries.applications ? DesktopEntries.applications.values : []

    function resolveAppIcon(iconName) {
        if (!iconName) return ""
        const s = String(iconName).trim()
        if (s === "") return ""
        if (s.startsWith("file://")) return s
        if (s.startsWith("/")) return "file://" + s
        return Quickshell.hasThemeIcon(s) ? Quickshell.iconPath(s, true) : ""
    }

    function _frecencyScore(appKey) {
        const map = Config.state.appFrecency
        if (!map || typeof map !== "object") return 0
        const count = Number(map[appKey] || 0)
        return Math.min(40, count * 6)
    }

    function _recordLaunch(appKey) {
        if (!appKey) return
        const prev = (Config.state.appFrecency && typeof Config.state.appFrecency === "object")
            ? Config.state.appFrecency
            : ({})
        const next = {}
        const keys = Object.keys(prev)
        for (let i = 0; i < keys.length; i++) {
            next[keys[i]] = prev[keys[i]]
        }
        next[appKey] = Number(next[appKey] || 0) + 1
        Config.state.appFrecency = next
    }

    function _subsequenceScore(haystack, needle) {
        let hi = 0
        let streak = 0
        let bestStreak = 0
        for (let ni = 0; ni < needle.length; ni++) {
            const ch = needle[ni]
            let found = false
            while (hi < haystack.length) {
                if (haystack[hi] === ch) {
                    found = true
                    streak++
                    if (streak > bestStreak) bestStreak = streak
                    hi++
                    break
                }
                streak = 0
                hi++
            }
            if (!found) return 0
        }
        return 12 + bestStreak * 4
    }

    function search(query, limit) {
        const q = (query || "").trim().toLowerCase()
        const maxCount = Math.max(1, limit || 40)
        const scored = []

        for (let i = 0; i < allEntries.length; i++) {
            const entry = allEntries[i]
            if (!entry || entry.noDisplay) continue
            const name = entry.name || ""
            if (name === "") continue

            const nameL = name.toLowerCase()
            const desc = entry.comment || entry.genericName || ""
            const descL = desc.toLowerCase()
            const kwL = (entry.keywords || "").toString().toLowerCase()
            const cmdL = (entry.execString || "").toLowerCase()
            const frec = _frecencyScore(name)

            let score = 0
            if (q === "") {
                score = 100 + frec
            } else if (nameL === q) {
                score = 500 + frec
            } else if (nameL.startsWith(q)) {
                score = 350 + frec
            } else if (nameL.indexOf(" " + q) >= 0 || nameL.indexOf("-" + q) >= 0) {
                score = 260 + frec
            } else if (nameL.indexOf(q) >= 0) {
                score = 200 + frec
            } else if (descL.indexOf(q) >= 0 || kwL.indexOf(q) >= 0) {
                score = 130 + frec
            } else if (cmdL.indexOf(q) >= 0) {
                score = 95 + frec
            } else {
                const sub = _subsequenceScore(nameL, q)
                if (sub > 0) score = sub + frec
            }

            if (score > 0) {
                scored.push({
                    entry: entry,
                    name: name,
                    description: desc,
                    iconSource: resolveAppIcon(entry.icon),
                    initial: name.charAt(0).toUpperCase(),
                    score: score
                })
            }
        }

        scored.sort((a, b) => {
            if (b.score !== a.score) return b.score - a.score
            return a.name.localeCompare(b.name)
        })

        return scored.slice(0, maxCount)
    }

    function launch(item) {
        if (!item || !item.entry) return
        _recordLaunch(item.name)
        item.entry.execute()
    }
}
