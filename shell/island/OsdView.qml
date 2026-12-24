import QtQuick
import Quickshell.Widgets
import "../core"
import "../services"

// Minimal, zero-clutter transient OSD view:
// - Slider OSD (volume/brightness): icon + flat accent progress bar + % (no redundant label!)
// - Media track pulse: rounded album art + title & artist
// - Compact event pill: icon + short value
Item {
    id: root

    readonly property bool active: IslandState.mode === "osd"
    readonly property bool isMedia: IslandState.osdType === "media"
    readonly property bool isWorkspace: IslandState.osdType === "workspace"
    readonly property bool isSlider: !isMedia && !isWorkspace && IslandState.osdValue >= 0

    readonly property int desiredWidth: {
        if (isMedia) return Math.min(320, Math.max(220, mediaRow.implicitWidth + 32))
        if (isWorkspace) return Math.max(164, workspaceRow.implicitWidth + 36)
        if (isSlider) return 224
        return Math.max(IslandState.osdType === "copy" ? 132 : 150, eventRow.implicitWidth + 36)
    }

    readonly property int desiredHeight: isMedia ? 52 : 40
    readonly property bool settled: active && opacity > 0.92

    width: desiredWidth
    height: desiredHeight
    opacity: active ? 1.0 : 0.0
    visible: opacity > 0.01

    Behavior on width {
        enabled: root.active && root.opacity > 0.25
        NumberAnimation { duration: Motion.morph; easing.type: Motion.curveExpo }
    }
    Behavior on height {
        enabled: root.active && root.opacity > 0.25
        NumberAnimation { duration: Motion.morph; easing.type: Motion.curveExpo }
    }
    Behavior on opacity {
        SequentialAnimation {
            PauseAnimation { duration: root.active ? Motion.ms(25) : 0 }
            NumberAnimation {
                duration: root.active ? Motion.ms(130) : Motion.ms(85)
                easing.type: root.active ? Easing.OutCubic : Easing.OutQuad
            }
        }
    }

    // 1. Label-free Slider OSD (Volume / Mute / Brightness)
    Item {
        id: sliderBox
        opacity: root.isSlider ? 1.0 : 0.0
        visible: opacity > 0.01
        anchors.fill: parent
        anchors.leftMargin: 16
        anchors.rightMargin: 16

        Behavior on opacity {
            enabled: root.opacity > 0.20
            NumberAnimation { duration: Motion.fast; easing.type: Motion.curveOut }
        }

        readonly property bool isMuted: IslandState.osdType === "volume" && AudioService.muted
        readonly property real shownVal: isMuted ? 0 : Math.max(0, Math.min(1, IslandState.osdValue))

        Text {
            id: sliderIcon
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            text: {
                if (IslandState.osdType === "brightness") return "\uf185"
                if (sliderBox.isMuted || sliderBox.shownVal <= 0.001) return "\uf026"
                if (sliderBox.shownVal < 0.45) return "\uf027"
                return "\uf028"
            }
            color: sliderBox.isMuted ? Theme.fgMuted : Theme.accent
            font.family: Theme.iconFont
            font.pixelSize: 14
        }

        Rectangle {
            anchors.left: sliderIcon.right
            anchors.leftMargin: 12
            anchors.right: pctLabel.left
            anchors.rightMargin: 12
            anchors.verticalCenter: parent.verticalCenter
            height: 7
            radius: 3.5
            color: Theme.surfaceElevated
            clip: true

            Rectangle {
                anchors.left: parent.left
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                width: parent.width * sliderBox.shownVal
                radius: 3.5
                color: sliderBox.isMuted ? Theme.fgDim : Theme.accent

                Behavior on width {
                    enabled: root.settled
                    NumberAnimation { duration: Motion.fast; easing.type: Motion.curveOut }
                }
            }
        }

        Text {
            id: pctLabel
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            width: 34
            horizontalAlignment: Text.AlignRight
            text: sliderBox.isMuted ? "0%" : (Math.round(sliderBox.shownVal * 100) + "%")
            color: sliderBox.isMuted ? Theme.fgMuted : Theme.fg
            font.family: Theme.bodyFont
            font.pixelSize: Theme.fontSizeXs + 1
            font.weight: Font.DemiBold
        }
    }

    // 2. Media Track-Change Pulse OSD
    Row {
        id: mediaRow
        opacity: root.isMedia ? 1.0 : 0.0
        visible: opacity > 0.01
        anchors.centerIn: parent
        spacing: 10

        Behavior on opacity {
            enabled: root.opacity > 0.20
            NumberAnimation { duration: Motion.fast; easing.type: Motion.curveOut }
        }

        ClippingRectangle {
            width: 32
            height: 32
            radius: 8
            color: Theme.surfaceElevated
            anchors.verticalCenter: parent.verticalCenter

            Image {
                id: pulseArt
                anchors.fill: parent
                source: IslandState.osdArtUrl
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                visible: status === Image.Ready
            }

            Text {
                anchors.centerIn: parent
                visible: pulseArt.status !== Image.Ready
                text: "\uf001"
                color: Theme.accent
                font.family: Theme.iconFont
                font.pixelSize: 12
            }
        }

        Column {
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(230, Math.max(120, Math.max(pulseTitle.implicitWidth, pulseArtist.implicitWidth)))
            spacing: 1

            Text {
                id: pulseTitle
                width: parent.width
                text: IslandState.osdText
                textFormat: Text.PlainText
                color: Theme.fg
                font.family: Theme.bodyFont
                font.pixelSize: Theme.fontSizeSm
                font.weight: Font.DemiBold
                elide: Text.ElideRight
            }

            Text {
                id: pulseArtist
                visible: IslandState.osdSubtitle !== ""
                width: parent.width
                text: IslandState.osdSubtitle
                textFormat: Text.PlainText
                color: Theme.fgMuted
                font.family: Theme.bodyFont
                font.pixelSize: Theme.fontSizeXs
                font.weight: Font.Medium
                elide: Text.ElideRight
            }
        }
    }

    // 3. Workspace Switcher OSD (flat dots + stretched accent pill + active index)
    Row {
        id: workspaceRow
        opacity: root.isWorkspace ? 1.0 : 0.0
        visible: opacity > 0.01
        anchors.centerIn: parent
        spacing: 12

        Behavior on opacity {
            enabled: root.opacity > 0.20
            NumberAnimation { duration: Motion.fast; easing.type: Motion.curveOut }
        }

        Row {
            anchors.verticalCenter: parent.verticalCenter
            spacing: 7

            Repeater {
                model: HyprlandService.workspaceSlots

                delegate: Rectangle {
                    required property var modelData

                    width: modelData.active ? 26 : 8
                    height: 8
                    radius: 4
                    anchors.verticalCenter: parent.verticalCenter
                    color: {
                        if (modelData.active) return Theme.accent
                        if (modelData.urgent) return Theme.red
                        if (wsOsdHover.hovered) return Theme.fgMuted
                        if (modelData.occupied) return Qt.rgba(Theme.fg.r, Theme.fg.g, Theme.fg.b, 0.50)
                        return Qt.rgba(Theme.fg.r, Theme.fg.g, Theme.fg.b, 0.18)
                    }

                    Behavior on width {
                        enabled: root.settled
                        NumberAnimation { duration: Motion.medium; easing.type: Motion.curveExpo }
                    }
                    Behavior on color {
                        ColorAnimation { duration: Motion.fast }
                    }

                    HoverHandler { id: wsOsdHover }
                    MouseArea {
                        anchors.fill: parent
                        anchors.margins: -4
                        cursorShape: Qt.PointingHandCursor
                        onClicked: HyprlandService.switchWorkspace(modelData.id)
                    }
                }
            }
        }

        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: String(HyprlandService.activeWorkspaceId)
            color: Theme.fg
            font.family: Theme.bodyFont
            font.pixelSize: Theme.fontSizeXs + 1
            font.weight: Font.DemiBold
        }
    }

    // 4. Compact Event Pill (Caps Lock / Night Light / Surface / Text-Only Copy / Status)
    Row {
        id: eventRow
        opacity: (!root.isSlider && !root.isMedia && !root.isWorkspace) ? 1.0 : 0.0
        visible: opacity > 0.01
        anchors.centerIn: parent
        spacing: 9

        Behavior on opacity {
            enabled: root.opacity > 0.20
            NumberAnimation { duration: Motion.fast; easing.type: Motion.curveOut }
        }

        Text {
            visible: IslandState.osdType !== "copy"
            anchors.verticalCenter: parent.verticalCenter
            text: {
                if (IslandState.osdType === "capslock-on" || IslandState.osdType === "capslock-off") return String.fromCodePoint(0xf0632)
                if (IslandState.osdType === "nightlight") return "\uf186"
                if (IslandState.osdType === "surface") return "\uf06e"
                return "\uf05a"
            }
            color: IslandState.osdType === "capslock-off" ? Theme.fgMuted : Theme.accent
            font.family: Theme.iconFont
            font.pixelSize: (IslandState.osdType === "capslock-on" || IslandState.osdType === "capslock-off") ? 15 : 13
        }

        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: IslandState.osdText
            color: IslandState.osdType === "capslock-off" ? Theme.fgMuted : Theme.fg
            font.family: Theme.bodyFont
            font.pixelSize: Theme.fontSizeSm
            font.weight: Font.DemiBold
        }
    }
}
