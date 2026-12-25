import QtQuick
import Quickshell.Widgets
import "../core"
import "../services"
import "../components"

// Expanded Dynamic Island Media Player Card (444 x 204):
// Layer 0: osu!-style beat-spawned Soft Ambient Orbs (or Soft Fluid Waves / Off)
// Layer 1: Clean flat borderless art, title/artist, audio output trigger, transport & live scrubber
Item {
    id: root

    signal openAudioMixerRequested()
    property int capsuleRadius: Math.max(Theme.radiusMedium + 10, 26)

    readonly property int layoutWidth: 444
    readonly property int layoutHeight: 204
    readonly property bool active: IslandState.mode === "mediaPlayer"
    readonly property bool settled: active && opacity > 0.96

    property bool scrubbing: false
    property real scrubPosition: 0

    readonly property real displayPosition: scrubbing ? scrubPosition : MediaService.position
    readonly property real displayProgress: MediaService.length > 0
        ? Math.max(0, Math.min(1, displayPosition / MediaService.length))
        : 0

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

    onActiveChanged: {
        if (active) {
            scrubbing = false
            IslandState.mediaScrubbing = false
            MediaService.syncPosition()
            forceActiveFocus()
            focusTimer.restart()
        } else {
            focus = false
            scrubbing = false
            IslandState.mediaScrubbing = false
        }
    }

    Timer {
        id: focusTimer
        interval: 20
        repeat: false
        onTriggered: {
            if (root.active) root.forceActiveFocus()
        }
    }

    onScrubbingChanged: {
        IslandState.mediaScrubbing = scrubbing
    }

    Keys.onPressed: event => {
        if (!root.active) return
        if (event.key === Qt.Key_Escape) {
            IslandState.close()
            event.accepted = true
        } else if (event.key === Qt.Key_Space) {
            MediaService.togglePlaying()
            event.accepted = true
        } else if (event.key === Qt.Key_Left) {
            if ((event.modifiers & Qt.ShiftModifier) || !MediaService.canSeek) {
                MediaService.previous()
            } else {
                MediaService.seekBy(-5)
            }
            event.accepted = true
        } else if (event.key === Qt.Key_Right) {
            if ((event.modifiers & Qt.ShiftModifier) || !MediaService.canSeek) {
                MediaService.next()
            } else {
                MediaService.seekBy(5)
            }
            event.accepted = true
        } else if (event.key === Qt.Key_P) {
            MediaService.previous()
            event.accepted = true
        } else if (event.key === Qt.Key_N) {
            MediaService.next()
            event.accepted = true
        }
    }

    // Layer 0: Audio-reactive lower-horizon visualizer background (inset cleanly inside capsule border)
    BeatOrbsVisualizer {
        anchors.fill: parent
        anchors.margins: Theme.borderWidth
        active: root.active && (Config.media.visualizerStyle || "orbs") === "orbs"
        intensity: Config.media.visualizerIntensity || 0.78
        cornerRadius: root.capsuleRadius
    }

    FluidWavesVisualizer {
        anchors.fill: parent
        anchors.margins: Theme.borderWidth
        active: root.active && (Config.media.visualizerStyle || "orbs") === "waves"
        intensity: Config.media.visualizerIntensity || 0.78
        reachRatio: 0.52
        cornerRadius: root.capsuleRadius
    }

    // Empty state if opened when no media player is running
    Column {
        anchors.centerIn: parent
        spacing: 8
        visible: !MediaService.hasPlayer

        NihiraIcon {
            anchors.horizontalCenter: parent.horizontalCenter
            name: "music"
            size: 26
            color: Theme.fgDim
        }

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: "Nothing playing"
            color: Theme.fgMuted
            font.family: Theme.bodyFont
            font.pixelSize: Theme.fontSizeMd
            font.weight: Font.Medium
        }
    }

    // Layer 1: Active Player Foreground Content
    Item {
        anchors.fill: parent
        anchors.leftMargin: 22
        anchors.rightMargin: 22
        anchors.topMargin: 18
        anchors.bottomMargin: 18
        visible: MediaService.hasPlayer

        // Top Row: Album Art + Track Info + Audio Output button
        Item {
            id: headerRow
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            height: 54

            ClippingRectangle {
                id: artThumb
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                width: 54
                height: 54
                radius: 13
                color: Theme.surfaceElevated

                Image {
                    id: artImage
                    anchors.fill: parent
                    source: MediaService.artUrl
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
                    visible: artImage.status !== Image.Ready
                    name: "music"
                    size: 20
                    color: Theme.accent
                }
            }

            Column {
                anchors.left: artThumb.right
                anchors.leftMargin: 14
                anchors.right: outputBtn.left
                anchors.rightMargin: 12
                anchors.verticalCenter: parent.verticalCenter
                spacing: 3

                Text {
                    width: parent.width
                    text: MediaService.title || "Untitled"
                    textFormat: Text.PlainText
                    color: Theme.fg
                    font.family: Theme.displayFont
                    font.pixelSize: 17
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                }

                Text {
                    width: parent.width
                    text: MediaService.artist || MediaService.identity || ""
                    textFormat: Text.PlainText
                    color: Qt.rgba(Theme.fg.r, Theme.fg.g, Theme.fg.b, 0.62)
                    font.family: Theme.bodyFont
                    font.pixelSize: 13
                    font.weight: Font.Medium
                    elide: Text.ElideRight
                }
            }

            // Quiet borderless Audio Output trigger (morphs to Control Center audio mixer)
            Rectangle {
                id: outputBtn
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                width: 34
                height: 34
                radius: 17
                color: outHover.hovered
                    ? Qt.rgba(Theme.fg.r, Theme.fg.g, Theme.fg.b, 0.14)
                    : "transparent"

                Behavior on color {
                    ColorAnimation { duration: Motion.fast }
                }

                NihiraIcon {
                    anchors.centerIn: parent
                    name: "headphones"
                    size: 16
                    color: outHover.hovered ? Theme.fg : Qt.rgba(Theme.fg.r, Theme.fg.g, Theme.fg.b, 0.72)

                    Behavior on color {
                        ColorAnimation { duration: Motion.fast }
                    }
                }

                HoverHandler { id: outHover }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.openAudioMixerRequested()
                }
            }
        }

        // Center Row: Pure flat borderless transport controls
        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            y: 78
            spacing: 42

            // Previous
            Item {
                width: 38
                height: 38
                anchors.verticalCenter: parent.verticalCenter
                opacity: MediaService.canPrevious ? (prevHover.hovered ? 1.0 : 0.88) : 0.30
                scale: prevMouse.pressed ? 0.88 : (prevHover.hovered ? 1.12 : 1.0)

                Behavior on scale {
                    NumberAnimation { duration: Motion.fast; easing.type: Motion.curveOut }
                }
                Behavior on opacity {
                    NumberAnimation { duration: Motion.fast }
                }

                NihiraIcon {
                    anchors.centerIn: parent
                    name: "prev"
                    size: 22
                    color: Theme.fg
                }

                HoverHandler { id: prevHover }
                MouseArea {
                    id: prevMouse
                    anchors.fill: parent
                    enabled: MediaService.canPrevious
                    cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onClicked: MediaService.previous()
                }
            }

            // Play / Pause
            Item {
                width: 44
                height: 44
                anchors.verticalCenter: parent.verticalCenter
                opacity: MediaService.canToggle ? 1.0 : 0.35
                scale: playMouse.pressed ? 0.88 : (playHover.hovered ? 1.12 : 1.0)

                Behavior on scale {
                    NumberAnimation { duration: Motion.fast; easing.type: Motion.curveOut }
                }

                NihiraIcon {
                    anchors.centerIn: parent
                    name: MediaService.isPlaying ? "pause" : "play"
                    size: 28
                    color: Theme.fg
                }

                HoverHandler { id: playHover }
                MouseArea {
                    id: playMouse
                    anchors.fill: parent
                    enabled: MediaService.canToggle
                    cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onClicked: MediaService.togglePlaying()
                }
            }

            // Next
            Item {
                width: 38
                height: 38
                anchors.verticalCenter: parent.verticalCenter
                opacity: MediaService.canNext ? (nextHover.hovered ? 1.0 : 0.88) : 0.30
                scale: nextMouse.pressed ? 0.88 : (nextHover.hovered ? 1.12 : 1.0)

                Behavior on scale {
                    NumberAnimation { duration: Motion.fast; easing.type: Motion.curveOut }
                }
                Behavior on opacity {
                    NumberAnimation { duration: Motion.fast }
                }

                NihiraIcon {
                    anchors.centerIn: parent
                    name: "next"
                    size: 22
                    color: Theme.fg
                }

                HoverHandler { id: nextHover }
                MouseArea {
                    id: nextMouse
                    anchors.fill: parent
                    enabled: MediaService.canNext
                    cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onClicked: MediaService.next()
                }
            }
        }

        // Bottom Row: Interactive Scrubbing Timeline
        Item {
            id: scrubberRow
            anchors.bottom: parent.bottom
            anchors.left: parent.left
            anchors.right: parent.right
            height: 22

            Text {
                id: elapsedLabel
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                width: 42
                text: MediaService.length > 0 ? MediaService.formatTime(root.displayPosition) : "00:00"
                color: Qt.rgba(Theme.fg.r, Theme.fg.g, Theme.fg.b, 0.58)
                font.family: Theme.bodyFont
                font.pixelSize: 12
                font.weight: Font.Medium
            }

            Text {
                id: durationLabel
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                width: 42
                horizontalAlignment: Text.AlignRight
                text: MediaService.length > 0 ? MediaService.formatTime(MediaService.length) : "LIVE"
                color: Qt.rgba(Theme.fg.r, Theme.fg.g, Theme.fg.b, 0.58)
                font.family: Theme.bodyFont
                font.pixelSize: 12
                font.weight: Font.Medium
            }

            // Track container
            Item {
                id: trackArea
                anchors.left: elapsedLabel.right
                anchors.leftMargin: 10
                anchors.right: durationLabel.left
                anchors.rightMargin: 10
                anchors.verticalCenter: parent.verticalCenter
                height: 22

                // Background rail
                Rectangle {
                    id: rail
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    height: (scrubHover.hovered || root.scrubbing) ? 5 : 4
                    radius: height / 2
                    color: Qt.rgba(Theme.fg.r, Theme.fg.g, Theme.fg.b, 0.22)

                    Behavior on height {
                        NumberAnimation { duration: Motion.fast; easing.type: Motion.curveOut }
                    }

                    // Active elapsed fill
                    Rectangle {
                        anchors.left: parent.left
                        anchors.top: parent.top
                        anchors.bottom: parent.bottom
                        width: Math.max(0, Math.min(parent.width, parent.width * root.displayProgress))
                        radius: parent.radius
                        color: Theme.fg

                        Behavior on width {
                            enabled: !root.scrubbing && root.settled
                            NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
                        }
                    }
                }

                // Scrubber thumb
                Rectangle {
                    visible: MediaService.length > 0
                    width: (scrubHover.hovered || root.scrubbing) ? 13 : 10
                    height: width
                    radius: width / 2
                    color: Theme.fg
                    anchors.verticalCenter: rail.verticalCenter
                    x: Math.max(0, Math.min(rail.width - width, rail.width * root.displayProgress - width / 2))

                    Behavior on x {
                        enabled: !root.scrubbing && root.settled
                        NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
                    }

                    Behavior on width {
                        NumberAnimation { duration: Motion.fast; easing.type: Motion.curveOut }
                    }
                }

                HoverHandler { id: scrubHover }

                MouseArea {
                    anchors.fill: parent
                    enabled: MediaService.canSeek
                    cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor

                    function updateFromX(mx) {
                        if (rail.width <= 0 || MediaService.length <= 0) return
                        const ratio = Math.max(0, Math.min(1, mx / rail.width))
                        root.scrubPosition = ratio * MediaService.length
                    }

                    onPressed: mouse => {
                        root.scrubbing = true
                        updateFromX(mouse.x)
                    }

                    onPositionChanged: mouse => {
                        if (root.scrubbing) {
                            updateFromX(mouse.x)
                        }
                    }

                    onReleased: mouse => {
                        if (root.scrubbing) {
                            updateFromX(mouse.x)
                            MediaService.seekTo(root.scrubPosition)
                            root.scrubbing = false
                        }
                    }

                    onCanceled: {
                        root.scrubbing = false
                    }
                }
            }
        }
    }
}
