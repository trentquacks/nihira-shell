import QtQuick
import "../core"

// Pure flat, borderless quick toggle tile (Dynamite / Apple Control Center grammar)
Rectangle {
    id: root

    required property string icon
    required property string title
    property string subtitle: ""
    property bool active: false
    property bool available: true

    signal clicked()
    signal scrolled(int delta)

    height: 64
    radius: Theme.radiusMedium + 2
    color: tileHover.hovered && available ? Theme.surfaceHover : Theme.surface
    opacity: available ? 1.0 : 0.52

    Behavior on color {
        ColorAnimation { duration: Motion.fast; easing.type: Motion.curveOut }
    }

    Row {
        anchors.fill: parent
        anchors.leftMargin: 13
        anchors.rightMargin: 13
        spacing: 12

        // Flat circular icon disc — solid accent fill when ON, muted dark disc when OFF
        Rectangle {
            width: 38
            height: 38
            radius: 19
            anchors.verticalCenter: parent.verticalCenter
            color: root.active ? Theme.accent : Theme.surfaceElevated

            Behavior on color {
                ColorAnimation { duration: Motion.fast; easing.type: Motion.curveOut }
            }

            Text {
                anchors.centerIn: parent
                text: root.icon
                color: root.active ? Theme.accentText : Theme.fgMuted
                font.family: Theme.iconFont
                font.pixelSize: 15
                verticalAlignment: Text.AlignVCenter
                horizontalAlignment: Text.AlignHCenter

                Behavior on color {
                    ColorAnimation { duration: Motion.fast; easing.type: Motion.curveOut }
                }
            }
        }

        Column {
            anchors.verticalCenter: parent.verticalCenter
            width: Math.max(20, parent.width - 50)
            spacing: 2

            Text {
                width: parent.width
                text: root.title
                color: Theme.fg
                font.family: Theme.bodyFont
                font.pixelSize: Theme.fontSizeSm + 1
                font.weight: Font.DemiBold
                elide: Text.ElideRight
            }

            Text {
                width: parent.width
                text: root.subtitle
                color: Theme.fgMuted
                font.family: Theme.bodyFont
                font.pixelSize: Theme.fontSizeXs
                font.weight: Font.Medium
                elide: Text.ElideRight
            }
        }
    }

    HoverHandler { id: tileHover }

    MouseArea {
        anchors.fill: parent
        enabled: root.available
        cursorShape: root.available ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: root.clicked()
    }

    WheelHandler {
        enabled: root.available
        onWheel: event => {
            root.scrolled(event.angleDelta.y > 0 ? 1 : -1)
        }
    }
}
