import QtQuick
import Quickshell.Widgets
import "../core"
import "../services"
import "../components"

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
        if (isWorkspace) return Math.max(134, Math.ceil(workspaceDots.steadyWidth) + 40)
        if (isSlider) return 224
        return Math.max(IslandState.osdType === "copy" ? 132 : 150, eventRow.implicitWidth + 36)
    }

    readonly property bool wsActive: active && isWorkspace
    property int _wsShownId: -1

    onWsActiveChanged: {
        wsReplayTimer.stop()
        if (wsActive) {
            const prev = HyprlandService.previousWorkspaceId
            const cur = HyprlandService.activeWorkspaceId
            _wsShownId = cur
            if (prev > 0 && prev !== cur) {
                workspaceDots.animateTransitions = false
                workspaceDots.displayedWorkspaceId = prev
                wsReplayTimer.restart()
            } else {
                workspaceDots.animateTransitions = true
                workspaceDots.displayedWorkspaceId = cur
            }
        } else {
            _wsShownId = -1
        }
    }

    Connections {
        target: HyprlandService
        function onActiveWorkspaceIdChanged() {
            if (root.wsActive && HyprlandService.activeWorkspaceId !== root._wsShownId) {
                wsReplayTimer.stop()
                root._wsShownId = HyprlandService.activeWorkspaceId
                workspaceDots.animateTransitions = true
                workspaceDots.displayedWorkspaceId = HyprlandService.activeWorkspaceId
            }
        }
    }

    Timer {
        id: wsReplayTimer
        interval: 55
        repeat: false
        onTriggered: {
            if (root.wsActive) {
                workspaceDots.animateTransitions = true
                workspaceDots.displayedWorkspaceId = HyprlandService.activeWorkspaceId
            }
        }
    }

    readonly property int desiredHeight: isMedia ? 52 : 40
    readonly property bool settled: active && opacity > 0.92

    width: desiredWidth
    height: desiredHeight
    opacity: 0.0
    visible: opacity > 0.01
    state: active ? "active" : ""

    Behavior on width {
        enabled: root.active && root.opacity > 0.25
        NumberAnimation { duration: Motion.morph; easing.type: Motion.curveExpo }
    }
    Behavior on height {
        enabled: root.active && root.opacity > 0.25
        NumberAnimation { duration: Motion.morph; easing.type: Motion.curveExpo }
    }

    states: State {
        name: "active"
        PropertyChanges { target: root; opacity: 1.0 }
    }

    transitions: [
        Transition {
            to: "active"
            SequentialAnimation {
                PauseAnimation { duration: Motion.ms(25) }
                NumberAnimation { property: "opacity"; duration: Motion.ms(130); easing.type: Easing.OutCubic }
            }
        },
        Transition {
            from: "active"
            NumberAnimation { property: "opacity"; duration: Motion.ms(85); easing.type: Easing.OutQuad }
        }
    ]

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

        NihiraIcon {
            id: sliderIcon
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            size: 16
            name: {
                if (IslandState.osdType === "brightness") return "sun"
                if (sliderBox.isMuted || sliderBox.shownVal <= 0.001) return "volume-mute"
                if (sliderBox.shownVal < 0.45) return "volume-low"
                return "volume-high"
            }
            color: sliderBox.isMuted ? Theme.fgMuted : Theme.accent

            Behavior on color { ColorAnimation { duration: Motion.fast } }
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
            width: 38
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
                sourceSize.width: 128
                sourceSize.height: 128
                asynchronous: true
                smooth: true
                mipmap: true
                visible: status === Image.Ready
            }

            NihiraIcon {
                anchors.centerIn: parent
                visible: pulseArt.status !== Image.Ready
                name: "music"
                size: 14
                color: Theme.accent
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

    // 3. Workspace Switcher OSD — Style 5 Numbered Mini Dynamic Islands (no redundant side digit!)
    Item {
        id: workspaceRow
        opacity: root.isWorkspace ? 1.0 : 0.0
        visible: opacity > 0.01
        anchors.centerIn: parent
        width: workspaceDots.steadyWidth
        height: workspaceDots.activeHeight

        Behavior on opacity {
            enabled: root.opacity > 0.20
            NumberAnimation { duration: Motion.fast; easing.type: Motion.curveOut }
        }

        WorkspaceDots {
            id: workspaceDots
            anchors.centerIn: parent
            displayedWorkspaceId: 1
            dotDiameter: 8
            activeWidth: 26
            activeHeight: 16
            dotSpacing: 7
            digitPixelSize: 10
            fromBar: false

            Component.onCompleted: displayedWorkspaceId = HyprlandService.activeWorkspaceId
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

        NihiraIcon {
            visible: IslandState.osdType !== "copy"
            anchors.verticalCenter: parent.verticalCenter
            size: (IslandState.osdType === "capslock-on" || IslandState.osdType === "capslock-off") ? 16 : 15
            name: {
                if (IslandState.osdType === "capslock-on" || IslandState.osdType === "capslock-off") return "caps-lock"
                if (IslandState.osdType === "nightlight") return "sun"
                if (IslandState.osdType === "surface") return "eye"
                if (IslandState.osdType === "autohide-on") return "eye-off"
                if (IslandState.osdType === "autohide-off") return "eye"
                return "info"
            }
            color: (IslandState.osdType === "capslock-off" || IslandState.osdType === "autohide-off") ? Theme.fgMuted : Theme.accent

            Behavior on color { ColorAnimation { duration: Motion.fast } }
        }

        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: IslandState.osdText
            color: (IslandState.osdType === "capslock-off" || IslandState.osdType === "autohide-off") ? Theme.fgMuted : Theme.fg
            font.family: Theme.bodyFont
            font.pixelSize: Theme.fontSizeSm
            font.weight: Font.DemiBold
        }
    }
}
