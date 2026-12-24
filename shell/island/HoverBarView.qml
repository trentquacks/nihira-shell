import QtQuick
import Quickshell.Widgets
import "../core"
import "../services"
import "../components"

// Layout A — Symmetrical Center-Clock Hover Bar (True Dynamic Island):
// - Center: SharedClock stays dead-center from Idle -> Hover (grows smoothly in place!)
// - Left: Workspaces (+ compact Date underneath when media is playing)
// - Right: Generous 42x42 Media block when playing (click title -> Media Player, art -> Play/Pause),
//          or clean right-aligned Date when nothing is playing
// - Layer 0: Calm bottom Fluid Waves or Beat Orbs (no settings button clutter!)
Item {
    id: root

    required property string dateText
    property int capsuleRadius: Math.max(Theme.radiusPill, 26)
    signal openControlCenter()
    signal openMediaPlayer()

    readonly property bool active: IslandState.mode === "hover"
    readonly property int layoutWidth: MediaService.hasPlayer ? 520 : 420
    readonly property int layoutHeight: 82

    width: layoutWidth
    height: layoutHeight
    opacity: active ? 1.0 : 0.0
    visible: opacity > 0.01

    Behavior on width {
        enabled: root.active && root.opacity > 0.4
        NumberAnimation { duration: Motion.morph; easing.type: Motion.curveExpo }
    }

    Behavior on opacity {
        SequentialAnimation {
            PauseAnimation { duration: root.active ? Motion.ms(45) : 0 }
            NumberAnimation {
                duration: root.active ? Motion.ms(175) : Motion.ms(90)
                easing.type: root.active ? Easing.OutCubic : Easing.OutQuad
            }
        }
    }

    // Layer 0: Audio-reactive hover bar visualizer (inset inside 1px capsule border so glow never bleeds over rim)
    FluidWavesVisualizer {
        anchors.fill: parent
        anchors.margins: Theme.borderWidth
        active: root.active && (Config.media.hoverVisualizer || "waves") === "waves"
        intensity: Config.media.visualizerIntensity || 0.78
        reachRatio: 0.56
        cornerRadius: root.capsuleRadius
    }

    BeatOrbsVisualizer {
        anchors.fill: parent
        anchors.margins: Theme.borderWidth
        active: root.active && (Config.media.hoverVisualizer || "waves") === "orbs"
        intensity: Config.media.visualizerIntensity || 0.78
        cornerRadius: root.capsuleRadius
    }

    // Left Zone: Horizontal Workspace Pills (+ compact Date underneath while music plays)
    Column {
        anchors.left: parent.left
        anchors.leftMargin: 24
        anchors.verticalCenter: parent.verticalCenter
        width: MediaService.hasPlayer ? 168 : 132
        spacing: 7

        Row {
            spacing: 6

            Repeater {
                model: HyprlandService.workspaceSlots

                delegate: Rectangle {
                    required property var modelData

                    width: modelData.active ? 24 : 7
                    height: 7
                    radius: 3.5
                    anchors.verticalCenter: parent.verticalCenter
                    color: {
                        if (modelData.active) return Theme.accent
                        if (modelData.urgent) return Theme.red
                        if (wsHover.hovered) return Theme.fgMuted
                        if (modelData.occupied) return Qt.rgba(Theme.fg.r, Theme.fg.g, Theme.fg.b, 0.48)
                        return Qt.rgba(Theme.fg.r, Theme.fg.g, Theme.fg.b, 0.18)
                    }

                    Behavior on width {
                        NumberAnimation { duration: Motion.medium; easing.type: Motion.curveExpo }
                    }
                    Behavior on color {
                        ColorAnimation { duration: Motion.fast }
                    }

                    HoverHandler { id: wsHover }
                    MouseArea {
                        anchors.fill: parent
                        anchors.margins: -4
                        cursorShape: Qt.PointingHandCursor
                        onClicked: HyprlandService.switchWorkspaceFromBar(modelData.id)
                    }
                }
            }
        }

        // Date sits quietly under Workspaces while music occupies the right zone
        Text {
            opacity: MediaService.hasPlayer ? 1.0 : 0.0
            visible: opacity > 0.01
            width: parent.width
            text: root.dateText
            color: leftDateHover.hovered ? Theme.fg : Theme.fgMuted
            font.family: Theme.bodyFont
            font.pixelSize: Theme.fontSizeXs + 1
            font.weight: Font.Medium
            elide: Text.ElideRight

            Behavior on opacity {
                enabled: root.active && root.opacity > 0.4
                NumberAnimation { duration: Motion.fast; easing.type: Motion.curveOut }
            }
            Behavior on color {
                ColorAnimation { duration: Motion.fast }
            }

            HoverHandler { id: leftDateHover }
            MouseArea {
                anchors.fill: parent
                anchors.margins: -4
                cursorShape: Qt.PointingHandCursor
                onClicked: root.openControlCenter()
            }
        }
    }

    // Right Zone (Idle / Nothing Playing): Symmetrical clean Date clickable to open Control Center
    Text {
        opacity: !MediaService.hasPlayer ? 1.0 : 0.0
        visible: opacity > 0.01
        anchors.right: parent.right
        anchors.rightMargin: 24
        anchors.verticalCenter: parent.verticalCenter
        width: 144
        horizontalAlignment: Text.AlignRight
        text: root.dateText
        color: rightDateHover.hovered ? Theme.fg : Theme.fgMuted
        font.family: Theme.bodyFont
        font.pixelSize: Theme.fontSizeSm
        font.weight: Font.Medium
        elide: Text.ElideRight

        Behavior on opacity {
            enabled: root.active && root.opacity > 0.4
            NumberAnimation { duration: Motion.fast; easing.type: Motion.curveOut }
        }
        Behavior on color {
            ColorAnimation { duration: Motion.fast }
        }

        HoverHandler { id: rightDateHover }
        MouseArea {
            anchors.fill: parent
            anchors.margins: -6
            cursorShape: Qt.PointingHandCursor
            onClicked: root.openControlCenter()
        }
    }

    // Right Zone (Music Playing): Generous 42x42 Album Art + Title/Artist
    Row {
        opacity: MediaService.hasPlayer ? 1.0 : 0.0
        visible: opacity > 0.01
        anchors.right: parent.right
        anchors.rightMargin: 22
        anchors.verticalCenter: parent.verticalCenter
        spacing: 10

        Behavior on opacity {
            enabled: root.active && root.opacity > 0.4
            NumberAnimation { duration: Motion.fast; easing.type: Motion.curveOut }
        }

        // Click title/artist to morph into Expanded Media Player card
        Item {
            anchors.verticalCenter: parent.verticalCenter
            width: 128
            height: 36

            Column {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: 2

                Text {
                    width: parent.width
                    horizontalAlignment: Text.AlignRight
                    text: MediaService.title
                    textFormat: Text.PlainText
                    color: mediaTextHover.hovered ? Theme.accent : Theme.fg
                    font.family: Theme.bodyFont
                    font.pixelSize: Theme.fontSizeSm
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight

                    Behavior on color {
                        ColorAnimation { duration: Motion.fast }
                    }
                }

                Text {
                    width: parent.width
                    horizontalAlignment: Text.AlignRight
                    text: MediaService.artist || MediaService.identity
                    textFormat: Text.PlainText
                    color: mediaTextHover.hovered ? Theme.fg : Theme.fgMuted
                    font.family: Theme.bodyFont
                    font.pixelSize: Theme.fontSizeXs
                    font.weight: Font.Medium
                    elide: Text.ElideRight

                    Behavior on color {
                        ColorAnimation { duration: Motion.fast }
                    }
                }
            }

            HoverHandler { id: mediaTextHover }
            MouseArea {
                anchors.fill: parent
                anchors.margins: -4
                cursorShape: Qt.PointingHandCursor
                onClicked: root.openMediaPlayer()
            }
        }

        // Generous 42x42 rounded album art thumbnail (left-click play/pause, right-click next, middle-click expand)
        ClippingRectangle {
            id: artBox
            width: 42
            height: 42
            radius: 10
            color: Theme.surfaceElevated
            anchors.verticalCenter: parent.verticalCenter

            Image {
                id: artImg
                anchors.fill: parent
                source: MediaService.artUrl
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                visible: status === Image.Ready
            }

            Text {
                anchors.centerIn: parent
                visible: artImg.status !== Image.Ready
                text: MediaService.isPlaying ? "\uf04c" : "\uf04b"
                color: Theme.accent
                font.family: Theme.iconFont
                font.pixelSize: 13
            }

            Rectangle {
                anchors.fill: parent
                color: Qt.rgba(0, 0, 0, 0.52)
                opacity: artHover.hovered ? 1.0 : 0.0
                Behavior on opacity { NumberAnimation { duration: Motion.fast } }

                Text {
                    anchors.centerIn: parent
                    text: MediaService.isPlaying ? "\uf04c" : "\uf04b"
                    color: "#ffffff"
                    font.family: Theme.iconFont
                    font.pixelSize: 13
                }
            }

            HoverHandler { id: artHover }
            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                cursorShape: Qt.PointingHandCursor
                onClicked: mouse => {
                    if (mouse.button === Qt.RightButton) {
                        MediaService.next()
                    } else if (mouse.button === Qt.MiddleButton) {
                        root.openMediaPlayer()
                    } else {
                        MediaService.togglePlaying()
                    }
                }
            }
            WheelHandler {
                onWheel: event => {
                    if (event.angleDelta.y > 0) MediaService.previous()
                    else MediaService.next()
                }
            }
        }
    }
}
