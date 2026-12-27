import QtQuick
import "../core"
import "../components"

// Spacious Dynamite-scale Power Menu Pill (480 x 146):
// - 5 large elevated borderless circular discs (Lock, Logout, Suspend, Reboot, Shutdown)
// - Single large, crisp, rounded dynamic label below (shows action name only until pressed!)
// - Lock runs immediately; Logout, Suspend, Reboot & Shutdown commit by press-and-hold
//   (draws ONLY a clean rounded progress arc line — no background border ring!)
Item {
    id: root

    readonly property bool active: IslandState.mode === "powerMenu"
    readonly property int layoutWidth: 480
    readonly property int layoutHeight: 146

    property int selectedIndex: 0
    property int holdingIndex: -1
    property real holdProgress: 0.0
    property bool showTapHoldHint: false

    // Keyboard vs stationary-mouse latch (mouse must move >4px before reclaiming focus)
    property bool _keyboardMode: false
    property real _lastMouseX: -1
    property real _lastMouseY: -1

    readonly property var actions: [
        { id: "lock",     icon: "lock",    label: "Lock",     holdingLabel: "Locking...",        danger: false, holdToConfirm: false },
        { id: "logout",   icon: "logout",  label: "Logout",   holdingLabel: "Hold to Logout",    danger: false, holdToConfirm: true  },
        { id: "suspend",  icon: "moon",    label: "Suspend",  holdingLabel: "Hold to Suspend",   danger: false, holdToConfirm: true  },
        { id: "reboot",   icon: "refresh", label: "Reboot",   holdingLabel: "Hold to Reboot",    danger: true,  holdToConfirm: true  },
        { id: "shutdown", icon: "power",   label: "Shutdown", holdingLabel: "Hold to Shutdown",  danger: true,  holdToConfirm: true  }
    ]

    readonly property var currentAction: actions[Math.max(0, Math.min(actions.length - 1, selectedIndex))]
    readonly property bool isHolding: holdingIndex >= 0

    width: layoutWidth
    height: layoutHeight
    opacity: 0.0
    visible: active || opacity > 0.01
    focus: active
    state: active ? "active" : ""

    states: State {
        name: "active"
        PropertyChanges { target: root; opacity: 1.0 }
    }

    transitions: [
        Transition {
            to: "active"
            SequentialAnimation {
                PauseAnimation { duration: Motion.ms(45) }
                NumberAnimation { property: "opacity"; duration: Motion.ms(175); easing.type: Easing.OutCubic }
            }
        },
        Transition {
            from: "active"
            NumberAnimation { property: "opacity"; duration: Motion.ms(90); easing.type: Easing.OutQuad }
        }
    ]

    onSelectedIndexChanged: {
        showTapHoldHint = false
        tapHintTimer.stop()
    }

    onActiveChanged: {
        if (active) {
            selectedIndex = 0
            showTapHoldHint = false
            tapHintTimer.stop()
            cancelHold(false)
            _keyboardMode = false
            _lastMouseX = -1
            _lastMouseY = -1
            forceActiveFocus()
            focusTimer.restart()
        } else {
            focus = false
            showTapHoldHint = false
            tapHintTimer.stop()
            cancelHold(false)
        }
    }

    onVisibleChanged: {
        if (visible && active) {
            forceActiveFocus()
        }
    }

    Timer {
        id: focusTimer
        interval: 40
        repeat: false
        onTriggered: {
            if (root.active) root.forceActiveFocus()
        }
    }

    Timer {
        id: tapHintTimer
        interval: 1200
        repeat: false
        onTriggered: root.showTapHoldHint = false
    }

    function beginAction(idx) {
        const act = actions[idx]
        if (!act) return
        selectedIndex = idx
        showTapHoldHint = false
        tapHintTimer.stop()
        if (!act.holdToConfirm) {
            LockState.runPowerAction(act.id)
            return
        }
        holdCancelAnim.stop()
        holdingIndex = idx
        holdProgress = 0.0
        holdFillAnim.restart()
    }

    function cancelHold(showHint) {
        const wasHolding = holdingIndex >= 0
        holdFillAnim.stop()
        if (wasHolding || holdProgress > 0.001) {
            holdingIndex = -1
            holdCancelAnim.restart()
            if (showHint && wasHolding) {
                showTapHoldHint = true
                tapHintTimer.restart()
            }
        }
    }

    NumberAnimation {
        id: holdFillAnim
        target: root
        property: "holdProgress"
        from: 0.0
        to: 1.0
        duration: 850
        easing.type: Easing.InOutQuad
        onFinished: {
            if (root.holdingIndex >= 0 && root.holdProgress >= 0.99) {
                const act = root.actions[root.holdingIndex]
                root.holdingIndex = -1
                root.holdProgress = 0.0
                if (act) LockState.runPowerAction(act.id)
            }
        }
    }

    NumberAnimation {
        id: holdCancelAnim
        target: root
        property: "holdProgress"
        to: 0.0
        duration: 180
        easing.type: Easing.OutQuad
    }

    Keys.onPressed: event => {
        if (!root.active) return

        if (event.key === Qt.Key_Escape) {
            if (root.isHolding) {
                root.cancelHold(false)
            } else {
                IslandState.close()
            }
            event.accepted = true
            return
        }

        if (event.key === Qt.Key_Left || event.key === Qt.Key_H) {
            root.cancelHold(false)
            root._keyboardMode = true
            root.selectedIndex = (root.selectedIndex - 1 + root.actions.length) % root.actions.length
            event.accepted = true
        } else if (event.key === Qt.Key_Right || event.key === Qt.Key_L || event.key === Qt.Key_Tab) {
            root.cancelHold(false)
            root._keyboardMode = true
            root.selectedIndex = (root.selectedIndex + 1) % root.actions.length
            event.accepted = true
        } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
            if (!event.isAutoRepeat) {
                root.beginAction(root.selectedIndex)
            }
            event.accepted = true
        }
    }

    Keys.onReleased: event => {
        if (!root.active) return
        if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) && !event.isAutoRepeat) {
            if (root.isHolding) {
                root.cancelHold(true)
            }
            event.accepted = true
        }
    }

    // Clean spacious vertical stack: 5 Large Discs -> Single Dynamic Rounded Label
    Column {
        anchors.centerIn: parent
        spacing: 14

        // 1. Spacious Row of 5 Large Borderless Discs + Pure Progress Arc Line
        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: 22

            Repeater {
                model: root.actions

                delegate: Item {
                    id: pwrItem
                    required property var modelData
                    required property int index

                    readonly property bool focused: root.selectedIndex === index
                    readonly property bool holdingThis: root.holdingIndex === index
                    readonly property real progress: holdingThis ? root.holdProgress : 0.0
                    readonly property color activeBg: modelData.danger ? Theme.red : Theme.accent
                    readonly property color activeFg: modelData.danger ? "#ffffff" : Theme.accentText

                    width: 66
                    height: 66
                    opacity: focused ? 1.0 : 0.44
                    scale: holdingThis ? (1.02 + progress * 0.06) : (focused ? 1.07 : 0.94)
                    y: focused ? -3 : 0

                    Behavior on opacity {
                        NumberAnimation { duration: Motion.fast; easing.type: Motion.curveOut }
                    }
                    Behavior on scale {
                        NumberAnimation { duration: Motion.fast; easing.type: Motion.curveExpo }
                    }
                    Behavior on y {
                        NumberAnimation { duration: Motion.fast; easing.type: Motion.curveExpo }
                    }

                    onProgressChanged: ringCanvas.requestPaint()
                    onHoldingThisChanged: ringCanvas.requestPaint()

                    // Pure filling arc line only (NO circular background border)
                    Canvas {
                        id: ringCanvas
                        anchors.fill: parent
                        visible: pwrItem.progress > 0.005

                        onPaint: {
                            const ctx = getContext("2d")
                            ctx.clearRect(0, 0, width, height)
                            if (pwrItem.progress <= 0.005) return

                            const cx = width * 0.5
                            const cy = height * 0.5
                            const r = width * 0.5 - 2.5

                            ctx.beginPath()
                            ctx.arc(cx, cy, r, -Math.PI * 0.5, -Math.PI * 0.5 + Math.PI * 2 * pwrItem.progress)
                            ctx.strokeStyle = pwrItem.activeBg
                            ctx.lineWidth = 3.2
                            ctx.lineCap = "round"
                            ctx.stroke()
                        }
                    }

                    // Generous 56x56 circular flat disc
                    Rectangle {
                        anchors.centerIn: parent
                        width: 56
                        height: 56
                        radius: 28
                        color: pwrItem.focused ? pwrItem.activeBg : Theme.surfaceElevated

                        Behavior on color {
                            ColorAnimation { duration: Motion.fast }
                        }

                        NihiraIcon {
                            anchors.centerIn: parent
                            name: pwrItem.modelData.icon
                            size: 24
                            color: pwrItem.focused ? pwrItem.activeFg : Theme.fg

                            Behavior on color {
                                ColorAnimation { duration: Motion.fast }
                            }
                        }
                    }

                    MouseArea {
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor

                        onPositionChanged: mouse => {
                            const pt = mapToItem(root, mouse.x, mouse.y)
                            if (root._keyboardMode) {
                                if (root._lastMouseX < 0) {
                                    root._lastMouseX = pt.x
                                    root._lastMouseY = pt.y
                                    return
                                }
                                if (Math.hypot(pt.x - root._lastMouseX, pt.y - root._lastMouseY) < 4) {
                                    return
                                }
                                root._keyboardMode = false
                            }
                            root._lastMouseX = pt.x
                            root._lastMouseY = pt.y
                            if (!root.isHolding) {
                                root.selectedIndex = pwrItem.index
                            }
                        }

                        onPressed: {
                            root.beginAction(pwrItem.index)
                        }

                        onReleased: {
                            if (root.holdingIndex === pwrItem.index) {
                                root.cancelHold(true)
                            }
                        }

                        onCanceled: {
                            if (root.holdingIndex === pwrItem.index) {
                                root.cancelHold(false)
                            }
                        }
                    }
                }
            }
        }

        // 2. Single Large Rounded Dynamic Label (shows ONLY action name until pressed!)
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: {
                if (root.isHolding) return root.currentAction.holdingLabel + "..."
                if (root.showTapHoldHint) return "Hold to confirm"
                return root.currentAction.label
            }
            color: {
                if (root.isHolding || root.showTapHoldHint) {
                    return root.currentAction.danger ? Theme.red : Theme.accent
                }
                return root.currentAction.danger ? Theme.red : Theme.fg
            }
            font.family: Theme.displayFont
            font.pixelSize: 15
            font.weight: Font.DemiBold

            Behavior on color {
                ColorAnimation { duration: Motion.fast }
            }
        }
    }
}
