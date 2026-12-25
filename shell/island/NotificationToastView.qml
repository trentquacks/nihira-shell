import QtQuick
import Quickshell
import Quickshell.Widgets
import "../core"
import "../services"
import "../components"

// Clean, flat, borderless in-island notification toast.
// Laid out at its fixed final width (416px) so text never re-wraps mid-expansion.
// Supports tactile swipe-up to dismiss (click-and-drag up OR touchpad/wheel swipe up).
Item {
    id: root

    readonly property int layoutWidth: 416
    readonly property bool active: IslandState.mode === "notification" && NotificationService.activeToast !== null
    readonly property var entry: NotificationService.activeToast
    // Preserve last entry while fading out so text/icon stay visible during the 85ms tuck-out
    property var displayEntry: null

    readonly property int desiredHeight: displayEntry ? Math.max(76, contentCol.implicitHeight + 34) : 76

    // Interactive swipe-up gesture state (read by IslandWindow for tactile capsule tug)
    property bool dragging: false
    property real contentOffsetY: 0
    property real capsuleOffsetY: 0
    property real _pressSceneY: 0
    property real _pressSceneX: 0
    property bool _didDrag: false
    property real _wheelAccum: 0

    onEntryChanged: {
        if (entry) displayEntry = entry
    }

    onActiveChanged: {
        if (active) {
            dragging = false
            _didDrag = false
            _wheelAccum = 0
            wheelResetTimer.stop()
            capsuleOffsetY = 0
            contentOffsetY = 0
        } else {
            dragging = false
            _wheelAccum = 0
            wheelResetTimer.stop()
            capsuleOffsetY = 0
        }
    }

    onVisibleChanged: {
        if (!visible && !active) {
            contentOffsetY = 0
            capsuleOffsetY = 0
            displayEntry = null
        }
    }

    Behavior on contentOffsetY {
        enabled: !root.dragging
        NumberAnimation { duration: Motion.morph; easing.type: Motion.curveExpo }
    }

    Behavior on capsuleOffsetY {
        enabled: !root.dragging
        NumberAnimation { duration: Motion.morph; easing.type: Motion.curveExpo }
    }

    function dismissWithSwipeUp() {
        if (!root.active || !root.entry) return
        root.dragging = false
        root._wheelAccum = 0
        wheelResetTimer.stop()
        // Subtle upward tuck as the toast fades out and capsule springs back to idle pill
        root.contentOffsetY = -32
        root.capsuleOffsetY = 0
        NotificationService.dismissEntry(root.entry)
    }

    Timer {
        id: wheelResetTimer
        interval: 180
        repeat: false
        onTriggered: {
            root._wheelAccum = 0
            if (!root.dragging && root.active) {
                root.contentOffsetY = 0
                root.capsuleOffsetY = 0
            }
        }
    }

    width: layoutWidth
    height: desiredHeight
    opacity: 0.0
    visible: opacity > 0.01
    state: active ? "active" : ""

    states: State {
        name: "active"
        PropertyChanges { target: root; opacity: 1.0 }
    }

    transitions: [
        Transition {
            to: "active"
            SequentialAnimation {
                PauseAnimation { duration: Motion.ms(35) }
                NumberAnimation { property: "opacity"; duration: Motion.ms(150); easing.type: Easing.OutCubic }
            }
        },
        Transition {
            from: "active"
            NumberAnimation { property: "opacity"; duration: Motion.ms(55); easing.type: Easing.OutQuad }
        }
    ]

    function _expandHomePath(p) {
        if (!p) return ""
        const home = Config.homeDir || ""
        if (home !== "") {
            if (p.startsWith("$HOME/")) return home + p.slice(5)
            if (p.startsWith("${HOME}/")) return home + p.slice(7)
            if (p.startsWith("~/")) return home + p.slice(1)
        }
        return p
    }

    function resolveMediaSource(raw) {
        if (!raw) return ""
        let s = _expandHomePath(String(raw).trim())
        if (s === "") return ""
        if (s.startsWith("file://") || s.startsWith("image://qsimage/")) return s
        if (s.startsWith("/")) return "file://" + s
        if (s.startsWith("image://icon/")) {
            const inner = _expandHomePath(s.slice("image://icon/".length))
            if (inner.startsWith("/")) return "file://" + inner
            if (inner.startsWith("file://")) return inner
            return Quickshell.hasThemeIcon(inner) ? s : ""
        }
        return Quickshell.hasThemeIcon(s) ? Quickshell.iconPath(s, true) : ""
    }

    readonly property string resolvedIconSource: {
        if (!displayEntry) return ""
        const fromImg = resolveMediaSource(displayEntry.image)
        if (fromImg !== "") return fromImg
        return resolveMediaSource(displayEntry.appIcon)
    }

    // Two-finger touchpad swipe-up or mouse wheel-up to dismiss
    WheelHandler {
        enabled: root.active
        onWheel: event => {
            const hasPixel = event.pixelDelta && event.pixelDelta.y !== 0
            const rawDelta = hasPixel ? event.pixelDelta.y : event.angleDelta.y
            const upward = event.inverted ? -rawDelta : rawDelta
            if (upward <= 0) return

            root._wheelAccum += upward
            wheelResetTimer.restart()

            const threshold = hasPixel ? 26 : 100
            const progress = Math.min(1.0, root._wheelAccum / threshold)
            root.contentOffsetY = -16 * progress
            root.capsuleOffsetY = -6 * progress

            if (root._wheelAccum >= threshold) {
                root.dismissWithSwipeUp()
            }
        }
    }

    // Click-and-drag upward to dismiss (left click still opens Control Center; right click dismisses)
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        cursorShape: root.dragging ? Qt.ClosedHandCursor : Qt.PointingHandCursor

        onPressed: mouse => {
            if (mouse.button === Qt.RightButton) return
            const pt = mapToItem(null, mouse.x, mouse.y)
            root._pressSceneX = pt.x
            root._pressSceneY = pt.y
            root._didDrag = false
            root.dragging = false
        }

        onPositionChanged: mouse => {
            if (!(mouse.buttons & Qt.LeftButton)) return
            const pt = mapToItem(null, mouse.x, mouse.y)
            const dy = pt.y - root._pressSceneY
            const dx = pt.x - root._pressSceneX
            if (!root._didDrag && (Math.abs(dy) > 7 || Math.abs(dx) > 7)) {
                root._didDrag = true
                root.dragging = true
            }
            if (!root.dragging) return

            if (dy < 0) {
                // Smooth upward pull with gentle rubber-band resistance
                const pull = Math.min(42, -dy)
                root.contentOffsetY = -pull * 0.72
                root.capsuleOffsetY = -Math.min(12, pull * 0.30)
                if (pull >= 38) {
                    root.dismissWithSwipeUp()
                }
            } else {
                // Soft downward rubber-band resistance
                const down = Math.min(10, dy * 0.18)
                root.contentOffsetY = down
                root.capsuleOffsetY = down * 0.4
            }
        }

        onReleased: mouse => {
            if (mouse.button === Qt.RightButton) return
            if (root._didDrag) {
                const pt = mapToItem(null, mouse.x, mouse.y)
                const dy = pt.y - root._pressSceneY
                root.dragging = false
                if (dy <= -20) {
                    root.dismissWithSwipeUp()
                } else {
                    root.contentOffsetY = 0
                    root.capsuleOffsetY = 0
                }
            }
        }

        onCanceled: {
            root.dragging = false
            root._didDrag = false
            root.contentOffsetY = 0
            root.capsuleOffsetY = 0
        }

        onClicked: mouse => {
            if (mouse.button === Qt.RightButton) {
                NotificationService.dismissEntry(root.entry)
            } else if (!root._didDrag) {
                IslandState.openMode("controlCenter")
            }
        }
    }

    // Content container shifts & subtly dims as you pull upward
    Item {
        anchors.fill: parent
        opacity: 1.0 - Math.min(0.45, Math.max(0, -root.contentOffsetY) / 56.0)
        transform: Translate { y: root.contentOffsetY }

        // Thin flat red indicator strip on left ONLY for critical urgency
        Rectangle {
            visible: root.displayEntry && !!root.displayEntry.critical
            anchors.left: parent.left
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            anchors.margins: 12
            width: 3
            radius: 1.5
            color: Theme.red
        }

        Row {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.leftMargin: (root.displayEntry && root.displayEntry.critical) ? 24 : 18
            anchors.rightMargin: 18
            spacing: 14

            // App icon / screenshot preview thumbnail (true rounded clip via ClippingRectangle)
            ClippingRectangle {
                width: 44
                height: 44
                radius: 12
                color: (root.displayEntry && root.displayEntry.critical) ? Theme.red : Theme.surfaceElevated
                anchors.top: parent.top
                anchors.topMargin: 1

                Image {
                    id: notifImg
                    anchors.fill: parent
                    source: root.resolvedIconSource
                    fillMode: Image.PreserveAspectCrop
                    sourceSize.width: 128
                    sourceSize.height: 128
                    asynchronous: true
                    cache: false
                    smooth: true
                    mipmap: true
                    visible: root.resolvedIconSource !== "" && status === Image.Ready && implicitWidth > 0
                }

                NihiraIcon {
                    anchors.centerIn: parent
                    visible: !notifImg.visible
                    name: (root.displayEntry && root.displayEntry.critical) ? "warning" : "bell"
                    size: 18
                    color: (root.displayEntry && root.displayEntry.critical) ? "#ffffff" : Theme.accent
                }
            }

            // Right content block (fixed final width from frame 0 -> continuous bump-free morph)
            Column {
                id: contentCol
                width: root.layoutWidth - ((root.displayEntry && root.displayEntry.critical) ? 24 : 18) - 18 - 44 - 14
                spacing: 4

                // Top line: Summary + subtle app name on right
                Item {
                    width: parent.width
                    height: summaryText.implicitHeight

                    Text {
                        id: summaryText
                        anchors.left: parent.left
                        anchors.right: appMetaText.left
                        anchors.rightMargin: 10
                        text: root.displayEntry ? root.displayEntry.summary : ""
                        textFormat: Text.PlainText
                        color: Theme.fg
                        font.family: Theme.bodyFont
                        font.pixelSize: Theme.fontSizeSm + 1
                        font.weight: Font.DemiBold
                        elide: Text.ElideRight
                    }

                    Text {
                        id: appMetaText
                        anchors.right: parent.right
                        anchors.baseline: summaryText.baseline
                        width: Math.min(implicitWidth, Math.round(parent.width * 0.34))
                        horizontalAlignment: Text.AlignRight
                        text: root.displayEntry ? root.displayEntry.appName : ""
                        textFormat: Text.PlainText
                        color: Theme.fgDim
                        font.family: Theme.bodyFont
                        font.pixelSize: Theme.fontSizeXs
                        font.weight: Font.Medium
                        elide: Text.ElideRight
                    }
                }

                // Body (up to 2 smooth wrapped lines)
                Text {
                    visible: text !== ""
                    width: parent.width
                    text: root.displayEntry ? root.displayEntry.body : ""
                    textFormat: Text.PlainText
                    color: Theme.fgMuted
                    font.family: Theme.bodyFont
                    font.pixelSize: Theme.fontSizeSm
                    font.weight: Font.Medium
                    wrapMode: Text.WordWrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                    lineHeight: 1.25
                }

                // Optional flat borderless action buttons (wraps cleanly onto extra rows if 3+ buttons)
                Flow {
                    visible: root.displayEntry && root.displayEntry.actions && root.displayEntry.actions.length > 0
                    width: parent.width
                    spacing: 8
                    topPadding: 6

                    Repeater {
                        model: (root.displayEntry && root.displayEntry.actions) ? root.displayEntry.actions : []

                        delegate: Rectangle {
                            required property var modelData

                            height: 26
                            width: Math.min(parent.width, Math.max(64, actLabel.implicitWidth + 20))
                            radius: 10
                            color: actHover.hovered ? Theme.accent : Theme.surfaceElevated

                            Behavior on color {
                                ColorAnimation { duration: Motion.fast }
                            }

                            Text {
                                id: actLabel
                                anchors.centerIn: parent
                                width: Math.min(implicitWidth, parent.width - 14)
                                horizontalAlignment: Text.AlignHCenter
                                text: modelData.text
                                textFormat: Text.PlainText
                                color: actHover.hovered ? Theme.accentText : Theme.fg
                                font.family: Theme.bodyFont
                                font.pixelSize: Theme.fontSizeXs + 1
                                font.weight: Font.DemiBold
                                elide: Text.ElideRight
                            }

                            HoverHandler { id: actHover }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: NotificationService.invokeAction(root.entry, modelData)
                            }
                        }
                    }
                }
            }
        }
    }
}
