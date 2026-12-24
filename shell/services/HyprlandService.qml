pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io

Singleton {
    id: root

    readonly property var focusedWorkspace: Hyprland.focusedWorkspace
    readonly property int activeWorkspaceId: focusedWorkspace ? focusedWorkspace.id : 1
    readonly property string focusedMonitorName: Hyprland.focusedMonitor ? Hyprland.focusedMonitor.name : ""

    // Automatically read Hyprland's general:gaps_out (top edge) so Reserve Space
    // `Window Space Gap = 0px` means truly 0px below the pill on ANY Hyprland config.
    property int gapsOutTop: 0
    property string _gapsBuf: ""

    Process {
        id: gapsProbe
        command: ["hyprctl", "getoption", "general:gaps_out", "-j"]
        running: true
        stdout: SplitParser {
            onRead: line => {
                root._gapsBuf += line
            }
        }
        onExited: code => {
            const raw = root._gapsBuf.trim()
            root._gapsBuf = ""
            if (code !== 0 || raw === "") return
            try {
                const parsed = JSON.parse(raw)
                if (parsed.custom !== undefined && parsed.custom !== null) {
                    const parts = String(parsed.custom).trim().split(/\s+/)
                    const v = parseInt(parts[0], 10)
                    if (!isNaN(v) && v >= 0) root.gapsOutTop = v
                } else if (parsed.int !== undefined && parsed.int !== null) {
                    const v = parseInt(parsed.int, 10)
                    if (!isNaN(v) && v >= 0) root.gapsOutTop = v
                }
            } catch (e) {
                // Keep previous gapsOutTop
            }
        }
    }

    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (event && event.name === "configreloaded") {
                root._gapsBuf = ""
                gapsProbe.running = false
                gapsProbe.running = true
            }
        }
    }

    // Compute clean ordered list of workspace slots (minimum 5, expanding if higher IDs exist)
    readonly property var workspaceSlots: {
        const wsList = Hyprland.workspaces ? Hyprland.workspaces.values : []
        const occupied = {}
        let maxId = 5

        for (let i = 0; i < wsList.length; i++) {
            const ws = wsList[i]
            if (!ws || ws.id <= 0) continue
            occupied[ws.id] = {
                ws: ws,
                urgent: !!ws.urgent,
                active: ws.id === activeWorkspaceId
            }
            if (ws.id > maxId && ws.id <= 10) {
                maxId = ws.id
            }
        }
        if (activeWorkspaceId > maxId && activeWorkspaceId <= 10) {
            maxId = activeWorkspaceId
        }

        const result = []
        for (let id = 1; id <= maxId; id++) {
            const info = occupied[id]
            result.push({
                id: id,
                occupied: !!info,
                active: id === activeWorkspaceId,
                urgent: info ? info.urgent : false
            })
        }
        return result
    }

    property bool suppressNextOsd: false

    Timer {
        id: suppressOsdTimer
        interval: 420
        repeat: false
        onTriggered: root.suppressNextOsd = false
    }

    function switchWorkspace(id) {
        if (id <= 0) return
        if (Hyprland.usingLua) {
            Hyprland.dispatch("hl.dsp.focus({ workspace = " + id + " })")
        } else {
            Hyprland.dispatch("workspace " + id)
        }
    }

    function switchWorkspaceFromBar(id) {
        if (id <= 0 || id === activeWorkspaceId) return
        suppressNextOsd = true
        suppressOsdTimer.restart()
        switchWorkspace(id)
    }

    function cycleWorkspace(delta) {
        const target = delta > 0 ? "e+1" : "e-1"
        if (Hyprland.usingLua) {
            Hyprland.dispatch('hl.dsp.focus({ workspace = "' + target + '" })')
        } else {
            Hyprland.dispatch("workspace " + target)
        }
    }
}
