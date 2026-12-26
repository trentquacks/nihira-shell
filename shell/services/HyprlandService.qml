pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io

Singleton {
    id: root

    readonly property var focusedWorkspace: Hyprland.focusedWorkspace
    readonly property int activeWorkspaceId: (focusedWorkspace && typeof focusedWorkspace.id === "number" && !isNaN(focusedWorkspace.id)) ? focusedWorkspace.id : 1
    readonly property string focusedMonitorName: Hyprland.focusedMonitor ? Hyprland.focusedMonitor.name : ""

    // Track previous workspace ID so Workspace OSD can replay prev -> cur deflate/inflate from idle
    property int previousWorkspaceId: 1
    property int _trackedActiveId: 1

    onActiveWorkspaceIdChanged: {
        if (activeWorkspaceId > 0 && activeWorkspaceId !== _trackedActiveId) {
            previousWorkspaceId = _trackedActiveId
            _trackedActiveId = activeWorkspaceId
        }
        fsProbeTimer.restart()
    }

    Component.onCompleted: {
        _trackedActiveId = activeWorkspaceId
        previousWorkspaceId = activeWorkspaceId
        fsProbeTimer.restart()
    }

    // Per-monitor fullscreen tracking (true fullscreen === 2, or floating borderless covering full monitor;
    // excludes Super+G maximized === 1 which keeps exclusiveZone bar space reserved).
    property var fullscreenMonitors: ({})
    property string _fsBuf: ""

    function isMonitorFullscreen(monName) {
        return !!(monName && fullscreenMonitors[monName])
    }

    function _runFsProbeNow() {
        fsProbeTimer.stop()
        root._fsBuf = ""
        fsProbe.running = false
        fsProbe.running = true
    }

    Timer {
        id: fsProbeTimer
        interval: 25
        repeat: false
        onTriggered: root._runFsProbeNow()
    }

    Process {
        id: fsProbe
        command: ["hyprctl", "clients", "-j"]
        running: true
        stdout: SplitParser {
            onRead: line => {
                root._fsBuf += line
            }
        }
        onExited: code => {
            const raw = root._fsBuf.trim()
            root._fsBuf = ""
            if (code !== 0 || raw === "") return
            try {
                const clients = JSON.parse(raw)
                if (!Array.isArray(clients)) return
                const mons = Hyprland.monitors ? Hyprland.monitors.values : []
                const activeWsToMon = {}
                for (let i = 0; i < mons.length; i++) {
                    const m = mons[i]
                    if (m && m.name && m.activeWorkspace) {
                        activeWsToMon[m.activeWorkspace.id] = m
                    }
                }
                const nextMap = {}
                for (let i = 0; i < clients.length; i++) {
                    const c = clients[i]
                    if (!c || !c.workspace || c.hidden || c.mapped === false) continue
                    const m = activeWsToMon[c.workspace.id]
                    if (!m) continue
                    const isTrueFs = (c.fullscreen === 2)
                    let isBorderlessFs = false
                    if (!isTrueFs && c.floating && Array.isArray(c.at) && Array.isArray(c.size) && m.width > 0 && m.height > 0) {
                        isBorderlessFs =
                            c.at[0] <= (m.x || 0) + 2 &&
                            c.at[1] <= (m.y || 0) + 2 &&
                            c.size[0] >= m.width - 4 &&
                            c.size[1] >= m.height - 4
                    }
                    if (isTrueFs || isBorderlessFs) {
                        nextMap[m.name] = true
                    }
                }
                const prevKeys = Object.keys(root.fullscreenMonitors).sort().join(",")
                const nextKeys = Object.keys(nextMap).sort().join(",")
                if (prevKeys !== nextKeys) {
                    root.fullscreenMonitors = nextMap
                }
            } catch (e) {
                // Ignore transient JSON errors during Hyprland reload
            }
        }
    }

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
            if (!event || !event.name) return
            const ev = event.name
            if (ev === "configreloaded") {
                root._gapsBuf = ""
                gapsProbe.running = false
                gapsProbe.running = true
                fsProbeTimer.restart()
            } else if (ev === "fullscreen") {
                root._runFsProbeNow()
            } else if (
                ev === "workspace" ||
                ev === "workspacev2" ||
                ev === "focusedmon" ||
                ev === "focusedmonv2" ||
                ev === "closewindow" ||
                ev === "openwindow" ||
                ev === "movewindow" ||
                ev === "movewindowv2" ||
                ev === "activespecial" ||
                ev === "activespecialv2" ||
                ev === "changefloatingmode"
            ) {
                fsProbeTimer.restart()
            }
        }
    }

    // Stable integer slot count (minimum 5, expanding up to 10) so Repeater delegates NEVER get destroyed on switch!
    readonly property int slotCount: {
        const wsList = Hyprland.workspaces ? Hyprland.workspaces.values : []
        let maxId = 5
        for (let i = 0; i < wsList.length; i++) {
            const ws = wsList[i]
            if (ws && ws.id > maxId && ws.id <= 10) {
                maxId = ws.id
            }
        }
        if (activeWorkspaceId > maxId && activeWorkspaceId <= 10) {
            maxId = activeWorkspaceId
        }
        return maxId
    }

    // Reactive lookup map for occupied / urgent metadata per workspace ID
    readonly property var workspaceStateMap: {
        const wsList = Hyprland.workspaces ? Hyprland.workspaces.values : []
        const map = {}
        for (let i = 0; i < wsList.length; i++) {
            const ws = wsList[i]
            if (!ws || ws.id <= 0) continue
            map[ws.id] = {
                occupied: true,
                urgent: !!ws.urgent
            }
        }
        return map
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
