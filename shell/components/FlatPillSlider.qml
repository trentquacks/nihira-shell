import QtQuick
import "../core"

// Unified flat borderless pill slider used across Control Center (Display Brightness, Sound, Mic).
Column {
    id: root

    required property string title
    required property string icon
    property string deviceLabel: ""
    property real value: 0.5
    property bool muted: false
    property bool mutedDanger: false
    property bool compact: false
    property bool showChevron: false
    property bool animateValue: true
    property bool interactiveIcon: true

    signal moved(real newValue)
    signal iconClicked()
    signal chevronClicked()

    readonly property int trackHeight: compact ? 26 : 28
    readonly property string valueText: muted ? "Muted" : (Math.round(value * 100) + "%")

    spacing: 8

    // Header: Title (+ quiet active device name) on left, percentage + optional drill chevron on right
    Item {
        width: parent.width
        height: 20

        Row {
            anchors.left: parent.left
            anchors.right: rightMeta.left
            anchors.rightMargin: 10
            anchors.verticalCenter: parent.verticalCenter
            spacing: 6

            Text {
                id: titleTxt
                anchors.verticalCenter: parent.verticalCenter
                text: root.title
                color: Theme.fg
                font.family: Theme.bodyFont
                font.pixelSize: Theme.fontSizeSm + 1
                font.weight: Font.DemiBold
            }

            Text {
                visible: root.deviceLabel !== ""
                anchors.verticalCenter: parent.verticalCenter
                width: Math.max(0, parent.width - titleTxt.implicitWidth - 6)
                text: "· " + root.deviceLabel
                textFormat: Text.PlainText
                color: Theme.fgDim
                font.family: Theme.bodyFont
                font.pixelSize: Theme.fontSizeXs
                font.weight: Font.Medium
                elide: Text.ElideRight
            }
        }

        Row {
            id: rightMeta
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: 8

            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: root.valueText
                color: (root.muted && root.mutedDanger) ? Theme.red : Theme.fgMuted
                font.family: Theme.bodyFont
                font.pixelSize: Theme.fontSizeXs + 1
                font.weight: Font.Medium

                Behavior on color { ColorAnimation { duration: Motion.fast } }
            }

            Rectangle {
                visible: root.showChevron
                width: 22
                height: 22
                radius: 11
                anchors.verticalCenter: parent.verticalCenter
                color: chevHover.hovered ? Theme.surfaceHover : Theme.surfaceElevated

                Behavior on color { ColorAnimation { duration: Motion.fast } }

                NihiraIcon {
                    anchors.centerIn: parent
                    name: "chevron-right"
                    size: 11
                    color: chevHover.hovered ? Theme.fg : Theme.fgMuted

                    Behavior on color { ColorAnimation { duration: Motion.fast } }
                }

                HoverHandler { id: chevHover }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.chevronClicked()
                }
            }
        }
    }

    // Thick borderless pill track
    Rectangle {
        id: track
        width: parent.width
        height: root.trackHeight
        radius: root.trackHeight / 2
        color: Qt.rgba(0, 0, 0, Theme.isLight ? 0.12 : 0.42)
        clip: true

        readonly property real clamped: Math.max(0, Math.min(1, root.muted ? 0 : root.value))
        readonly property real fillWidth: Math.max(32, width * clamped)

        Rectangle {
            anchors.left: parent.left
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            width: track.fillWidth
            radius: track.radius
            color: root.muted ? Theme.surfaceElevated : Theme.accent

            Behavior on width {
                enabled: !dragArea.pressed && root.animateValue
                NumberAnimation { duration: Motion.fast; easing.type: Motion.curveOut }
            }
            Behavior on color {
                ColorAnimation { duration: Motion.fast }
            }
        }

        // Mute / toggle icon hit zone inside left end of pill
        Item {
            width: 32
            height: parent.height
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            z: 2

            NihiraIcon {
                anchors.centerIn: parent
                name: root.icon
                size: root.compact ? 15 : 16
                color: root.muted ? (root.mutedDanger ? Theme.red : Theme.fgMuted) : Theme.accentText

                Behavior on color { ColorAnimation { duration: Motion.fast } }
            }

            MouseArea {
                anchors.fill: parent
                enabled: root.interactiveIcon
                cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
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
                if (root.interactiveIcon && mouse.x <= 32) return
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
