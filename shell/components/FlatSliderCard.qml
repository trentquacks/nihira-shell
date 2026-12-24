import QtQuick
import "../core"

// Pure flat, borderless slider card with thick pill bar and optional expandable sub-panel
Rectangle {
    id: root

    required property string title
    required property string icon
    property real value: 0.5 // 0.0 .. 1.0
    property bool muted: false
    property bool expandable: false
    property bool expanded: false
    property bool animateValue: true
    property string valueLabel: Math.round(value * 100) + "%"

    default property alias drawerContent: drawerInner.data

    signal moved(real newValue)
    signal iconClicked()
    signal toggleExpanded()

    radius: Theme.radiusMedium + 2
    color: Theme.surface
    clip: true

    implicitHeight: mainCol.implicitHeight + 28
    readonly property int collapsedHeight: 20 + 10 + 28 + 28
    readonly property int targetHeight: root.expanded
        ? (collapsedHeight + drawerInner.implicitHeight)
        : collapsedHeight

    Column {
        id: mainCol
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: 14
        spacing: 0

        Column {
            width: parent.width
            spacing: 10

            // Header row: label left, percentage + flat expand chevron right
            Item {
                width: parent.width
                height: 20

                Text {
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.title
                    color: Theme.fg
                    font.family: Theme.bodyFont
                    font.pixelSize: Theme.fontSizeSm + 1
                    font.weight: Font.DemiBold
                }

                Row {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 8

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.muted ? "Muted" : root.valueLabel
                        color: Theme.fgMuted
                        font.family: Theme.bodyFont
                        font.pixelSize: Theme.fontSizeXs + 1
                        font.weight: Font.Medium
                    }

                    Rectangle {
                        visible: root.expandable
                        width: 22
                        height: 22
                        radius: 11
                        anchors.verticalCenter: parent.verticalCenter
                        color: chevHover.hovered ? Theme.surfaceHover : Theme.surfaceElevated

                        Behavior on color {
                            ColorAnimation { duration: Motion.fast }
                        }

                        Text {
                            anchors.centerIn: parent
                            text: "\uf054"
                            color: Theme.fgMuted
                            font.family: Theme.iconFont
                            font.pixelSize: 10
                            rotation: root.expanded ? 90 : 0

                            Behavior on rotation {
                                NumberAnimation { duration: Motion.medium; easing.type: Motion.curveOut }
                            }
                        }

                        HoverHandler { id: chevHover }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.toggleExpanded()
                        }
                    }
                }
            }

            // Thick pill slider bar
            Rectangle {
                id: track
                width: parent.width
                height: 28
                radius: 14
                color: Qt.rgba(0, 0, 0, Theme.isLight ? 0.12 : 0.42)
                clip: true

                readonly property real clamped: Math.max(0, Math.min(1, root.muted ? 0 : root.value))
                readonly property real fillWidth: Math.max(32, width * clamped)

                Rectangle {
                    id: fillBar
                    anchors.left: parent.left
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    width: track.fillWidth
                    radius: 14
                    color: root.muted ? Theme.surfaceElevated : Theme.accent

                    Behavior on width {
                        enabled: !dragArea.pressed && root.animateValue
                        NumberAnimation { duration: Motion.fast; easing.type: Motion.curveOut }
                    }
                    Behavior on color {
                        ColorAnimation { duration: Motion.fast }
                    }
                }

                // Interactive icon inside left end of slider pill (click to mute/toggle)
                Item {
                    id: iconHit
                    width: 32
                    height: parent.height
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    z: 2

                    Text {
                        anchors.centerIn: parent
                        text: root.icon
                        color: root.muted ? Theme.fgMuted : Theme.accentText
                        font.family: Theme.iconFont
                        font.pixelSize: 13
                    }

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.iconClicked()
                    }
                }

                MouseArea {
                    id: dragArea
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor

                    function updateFromX(mx) {
                        const ratio = Math.max(0, Math.min(1, mx / Math.max(1, track.width)))
                        root.moved(ratio)
                    }

                    onPressed: mouse => {
                        if (mouse.x <= 32) return
                        updateFromX(mouse.x)
                    }
                    onPositionChanged: mouse => {
                        if (pressed) updateFromX(mouse.x)
                    }
                }

                WheelHandler {
                    onWheel: event => {
                        const step = event.angleDelta.y > 0 ? 0.05 : -0.05
                        root.moved(Math.max(0, Math.min(1, root.value + step)))
                    }
                }
            }
        }

        // Optional inline expanded drawer (topPadding keeps the 10px gap inside the continuous height morph — zero staircase drop!)
        Item {
            id: drawerContainer
            width: parent.width
            height: root.expanded ? drawerInner.implicitHeight : 0
            clip: true
            opacity: root.expanded ? 1.0 : 0.0

            Behavior on height {
                enabled: root.animateValue
                NumberAnimation { duration: Motion.morph; easing.type: Motion.curveExpo }
            }
            Behavior on opacity {
                enabled: root.animateValue
                NumberAnimation { duration: Motion.fast; easing.type: Motion.curveOut }
            }

            Column {
                id: drawerInner
                width: parent.width
                topPadding: root.expandable ? 10 : 0
                spacing: 8
            }
        }
    }
}
