import QtQuick
import "../core"

// Pure flat, borderless quick toggle tile (Dynamite / Apple Control Center grammar).
// When `drillable: true`, clicking the circular icon disc toggles power (`clicked`) while
// clicking the tile body or right chevron drills into the detail subpage (`drillClicked`).
Rectangle {
    id: root

    required property string icon
    required property string title
    property string subtitle: ""
    property bool active: false
    property bool available: true
    property bool drillable: false

    signal clicked()
    signal drillClicked()
    signal scrolled(int delta)

    height: 62
    radius: Theme.radiusMedium + 2
    color: tileHover.hovered && available ? Theme.surfaceHover : Theme.surface
    opacity: available ? 1.0 : 0.52

    Behavior on color {
        ColorAnimation { duration: Motion.fast; easing.type: Motion.curveOut }
    }

    HoverHandler { id: tileHover }

    // Body hit area sits BELOW the icon disc so disc clicks strictly toggle power when drillable
    MouseArea {
        anchors.fill: parent
        enabled: root.available
        cursorShape: root.available ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: {
            if (root.drillable) {
                root.drillClicked()
            } else {
                root.clicked()
            }
        }
    }

    WheelHandler {
        enabled: root.available
        onWheel: event => {
            root.scrolled(event.angleDelta.y > 0 ? 1 : -1)
        }
    }

    Row {
        anchors.fill: parent
        anchors.leftMargin: 12
        anchors.rightMargin: 12
        spacing: 11

        // Flat circular icon disc — solid accent fill when ON, muted dark disc when OFF
        Rectangle {
            id: iconDisc
            width: 36
            height: 36
            radius: 18
            anchors.verticalCenter: parent.verticalCenter
            color: root.active ? Theme.accent : Theme.surfaceElevated
            scale: (root.drillable && discHover.hovered && root.available) ? 1.07 : 1.0

            Behavior on color {
                ColorAnimation { duration: Motion.fast; easing.type: Motion.curveOut }
            }
            Behavior on scale {
                NumberAnimation { duration: Motion.fast; easing.type: Motion.curveOut }
            }

            NihiraIcon {
                anchors.centerIn: parent
                name: root.icon
                size: 18
                color: root.active ? Theme.accentText : Theme.fgMuted

                Behavior on color {
                    ColorAnimation { duration: Motion.fast; easing.type: Motion.curveOut }
                }
            }

            HoverHandler { id: discHover }
            MouseArea {
                anchors.fill: parent
                enabled: root.available && root.drillable
                cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                onClicked: root.clicked()
            }
        }

        Column {
            anchors.verticalCenter: parent.verticalCenter
            width: Math.max(20, parent.width - 36 - 11 - (root.drillable ? 23 : 0))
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

        // Subtle drill-down chevron on Wi-Fi / Bluetooth tiles
        NihiraIcon {
            visible: root.drillable
            anchors.verticalCenter: parent.verticalCenter
            name: "chevron-right"
            size: 12
            color: tileHover.hovered ? Theme.fg : Theme.fgDim

            Behavior on color {
                ColorAnimation { duration: Motion.fast }
            }
        }
    }
}
