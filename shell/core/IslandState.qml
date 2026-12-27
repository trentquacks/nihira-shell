pragma Singleton

import QtQuick
import Quickshell

Singleton {
    id: root

    // Finite island modes:
    // "idle" | "hover" | "osd" | "notification" | "controlCenter" | "mediaPlayer" | "launcher" | "clipboard" | "themePicker" | "wallpaperPicker" | "powerMenu"
    property string mode: "idle"
    property bool pointerInside: false
    property bool hoverFootprintInside: false
    property bool mediaScrubbing: false
    property string osdReturnMode: "" // "" | "hover" | "mediaPlayer"
    property bool _suppressHover: false
    property bool _osdForceIdle: false

    // Transient OSD payload
    property string osdType: ""
    property string osdText: ""
    property string osdSubtitle: ""
    property string osdArtUrl: ""
    property real osdValue: -1

    readonly property bool expandPending: expandTimer.running

    readonly property bool isInteractive:
        mode === "controlCenter" ||
        mode === "mediaPlayer" ||
        mode === "launcher" ||
        mode === "clipboard" ||
        mode === "themePicker" ||
        mode === "wallpaperPicker" ||
        mode === "powerMenu"

    onMediaScrubbingChanged: {
        if (!mediaScrubbing && mode === "mediaPlayer" && !pointerInside) {
            mediaCollapseTimer.restart()
        }
    }

    function setPointerInside(inside) {
        pointerInside = inside

        // Expanded Media Player gracefully deflates back to idle when pointer hovers out
        if (mode === "mediaPlayer") {
            if (inside) {
                mediaCollapseTimer.stop()
            } else if (!mediaScrubbing) {
                mediaCollapseTimer.restart()
            }
            return
        }

        if (isInteractive) return

        // Pause notification toast dismissal while pointer is hovering over it
        if (mode === "notification") {
            if (inside) {
                notifTimer.stop()
            } else {
                notifTimer.interval = 1600
                notifTimer.restart()
            }
            return
        }

        if (inside) {
            collapseTimer.stop()
            osdLeaveCheckTimer.stop()
            if (mode === "idle" && !_suppressHover) {
                expandTimer.restart()
            }
        } else {
            _suppressHover = false
            _osdForceIdle = false
            expandTimer.stop()
            if (mode === "hover") {
                collapseTimer.restart()
            } else if (mode === "osd" && osdReturnMode !== "") {
                // Verify on the next tick whether pointer moved into the wider Hover/Media footprint or left completely
                osdLeaveCheckTimer.restart()
            }
        }
    }

    function setHoverFootprintInside(inside) {
        hoverFootprintInside = inside
        if (mode === "osd" && osdReturnMode !== "" && !inside && !pointerInside) {
            osdReturnMode = ""
        }
    }

    function openMode(targetMode) {
        expandTimer.stop()
        collapseTimer.stop()
        mediaCollapseTimer.stop()
        osdTimer.stop()
        notifTimer.stop()
        osdReturnMode = ""
        _osdForceIdle = false
        mode = targetMode
    }

    function toggleMode(targetMode) {
        if (mode === targetMode) {
            close()
        } else {
            openMode(targetMode)
        }
    }

    function openLauncher(submode) {
        toggleMode(submode === "clipboard" ? "clipboard" : "launcher")
    }

    function showOsd(type, text, value, durationMs, subtitle, artUrl) {
        // Allow transient OSD over Idle, Hover Bar, existing OSD, and Media Player (never over Launcher/ControlCenter/Pickers)
        if (isInteractive && mode !== "mediaPlayer") return
        if (mode === "hover" || mode === "mediaPlayer") {
            osdReturnMode = mode
        } else if (mode !== "osd") {
            osdReturnMode = ""
        }
        osdType = type || "info"
        osdText = text || ""
        osdSubtitle = subtitle || ""
        osdArtUrl = artUrl || ""
        osdValue = (value === undefined || value === null) ? -1 : value
        expandTimer.stop()
        collapseTimer.stop()
        mediaCollapseTimer.stop()
        notifTimer.stop()
        mediaScrubbing = false
        mode = "osd"
        osdTimer.interval = durationMs || 1500
        osdTimer.restart()
    }

    function showNotificationToast(durationMs) {
        if (isInteractive) return
        expandTimer.stop()
        collapseTimer.stop()
        osdTimer.stop()
        mode = "notification"
        notifTimer.interval = Math.max(1800, Math.min(15000, durationMs || 5000))
        notifTimer.restart()
    }

    function close() {
        expandTimer.stop()
        collapseTimer.stop()
        mediaCollapseTimer.stop()
        osdTimer.stop()
        notifTimer.stop()
        mediaScrubbing = false
        osdReturnMode = ""
        // Suppress immediate hover re-expand if cursor happens to sit over the closing panel
        _suppressHover = true
        _osdForceIdle = true
        hoverCooldownTimer.restart()
        mode = "idle"
    }

    Timer {
        id: hoverCooldownTimer
        interval: Math.max(380, Motion.ms(380))
        repeat: false
        onTriggered: root._suppressHover = false
    }

    Timer {
        id: expandTimer
        interval: Math.max(0, Config.motion.hoverExpandDelayMs)
        repeat: false
        onTriggered: {
            if (root.pointerInside && root.mode === "idle") {
                root.mode = "hover"
            }
        }
    }

    Timer {
        id: collapseTimer
        interval: Math.max(0, Config.motion.hoverCollapseDelayMs)
        repeat: false
        onTriggered: {
            if (!root.pointerInside && root.mode === "hover") {
                root.mode = "idle"
            }
        }
    }

    Timer {
        id: mediaCollapseTimer
        interval: Math.max(180, Config.motion.hoverCollapseDelayMs)
        repeat: false
        onTriggered: {
            if (!root.pointerInside && root.mode === "mediaPlayer" && !root.mediaScrubbing) {
                root.close()
            }
        }
    }

    Timer {
        id: osdLeaveCheckTimer
        interval: 40
        repeat: false
        onTriggered: {
            if (root.mode === "osd" && root.osdReturnMode !== "" && !root.pointerInside && !root.hoverFootprintInside) {
                root.osdReturnMode = ""
            }
        }
    }

    Timer {
        id: osdTimer
        interval: 1500
        repeat: false
        onTriggered: {
            if (root.mode === "osd") {
                const stillOver = root.pointerInside || root.hoverFootprintInside
                let target = "idle"
                if (root.osdReturnMode !== "" && stillOver) {
                    target = root.osdReturnMode
                } else if (root.pointerInside && !root._suppressHover && !root._osdForceIdle) {
                    target = "hover"
                }
                root.osdReturnMode = ""
                root._osdForceIdle = false
                root.mode = target
            }
        }
    }

    Timer {
        id: notifTimer
        interval: 5000
        repeat: false
        onTriggered: {
            if (root.mode === "notification" && !root.pointerInside) {
                root.mode = "idle"
            }
        }
    }
}
