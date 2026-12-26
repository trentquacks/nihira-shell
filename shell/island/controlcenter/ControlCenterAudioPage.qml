import QtQuick
import "../../core"
import "../../services"
import "../../components"

// Page 4 of Control Center: Audio Devices (Output Sinks + Input Microphones + Per-App Streams)
Item {
    id: root

    required property bool shown
    required property bool animatePages
    property int layoutWidth: 436

    signal backRequested()

    readonly property int targetHeight: Math.max(230, audioStack.implicitHeight + 40)

    function resetScroll() {
        audioFlickable.contentY = 0
    }

    width: layoutWidth
    height: targetHeight
    x: 14
    opacity: 0.0
    visible: shown || opacity > 0.01
    state: shown ? "shown" : ""

    states: State {
        name: "shown"
        PropertyChanges { target: root; x: 0; opacity: 1.0 }
    }

    transitions: [
        Transition {
            enabled: root.animatePages
            to: "shown"
            ParallelAnimation {
                SequentialAnimation {
                    PauseAnimation { duration: Motion.ms(35) }
                    NumberAnimation { property: "opacity"; duration: Motion.ms(170); easing.type: Easing.OutCubic }
                }
                NumberAnimation { property: "x"; duration: Motion.morph; easing.type: Motion.curveExpo }
            }
        },
        Transition {
            enabled: root.animatePages
            from: "shown"
            ParallelAnimation {
                NumberAnimation { property: "opacity"; duration: Motion.ms(85); easing.type: Easing.OutQuad }
                NumberAnimation { property: "x"; duration: Motion.ms(140); easing.type: Easing.OutQuad }
            }
        }
    ]

    Column {
        id: audioStack
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: 20
        spacing: 12

        // Subpage Header: <- Audio
        Item {
            width: parent.width
            height: 26

            Rectangle {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                height: 28
                width: audioBackRow.implicitWidth + 12
                radius: 10
                color: audioBackHover.hovered ? Theme.surfaceHover : "transparent"

                Behavior on color { ColorAnimation { duration: Motion.fast } }

                Row {
                    id: audioBackRow
                    anchors.centerIn: parent
                    spacing: 7

                    NihiraIcon {
                        anchors.verticalCenter: parent.verticalCenter
                        name: "chevron-left"
                        size: 13
                        color: Theme.fgMuted
                    }

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "Audio"
                        color: Theme.fg
                        font.family: Theme.displayFont
                        font.pixelSize: Theme.fontSizeMd + 1
                        font.weight: Font.DemiBold
                    }
                }

                HoverHandler { id: audioBackHover }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.backRequested()
                }
            }
        }

        Flickable {
            id: audioFlickable
            width: parent.width
            height: Math.min(340, audioContentCol.implicitHeight)
            contentWidth: width
            contentHeight: audioContentCol.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            Column {
                id: audioContentCol
                width: audioFlickable.width
                spacing: 8

                // Output Devices
                Text {
                    text: "OUTPUT DEVICES"
                    color: Theme.fgDim
                    font.family: Theme.bodyFont
                    font.pixelSize: 10
                    font.weight: Font.Bold
                    font.letterSpacing: 0.8
                }

                Repeater {
                    model: AudioService.sinks

                    delegate: Rectangle {
                        required property var modelData
                        readonly property bool isDefault: AudioService.defaultSink && modelData.id === AudioService.defaultSink.id

                        width: audioContentCol.width
                        height: 38
                        radius: 12
                        color: isDefault
                            ? Theme.accent
                            : (sinkHover.hovered ? Theme.surfaceHover : Theme.surface)

                        Behavior on color { ColorAnimation { duration: Motion.fast } }

                        Row {
                            anchors.fill: parent
                            anchors.leftMargin: 12
                            anchors.rightMargin: 12
                            spacing: 10

                            NihiraIcon {
                                anchors.verticalCenter: parent.verticalCenter
                                name: AudioService.sinkIconFor(modelData)
                                size: 14
                                color: isDefault ? Theme.accentText : Theme.fgMuted
                            }

                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                width: parent.width - 26
                                text: AudioService.nodeLabel(modelData)
                                textFormat: Text.PlainText
                                color: isDefault ? Theme.accentText : Theme.fg
                                font.family: Theme.bodyFont
                                font.pixelSize: Theme.fontSizeSm
                                font.weight: isDefault ? Font.DemiBold : Font.Medium
                                elide: Text.ElideRight
                            }
                        }

                        HoverHandler { id: sinkHover }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: AudioService.setDefaultSink(modelData)
                        }
                    }
                }

                // Input Devices (Microphones)
                Text {
                    visible: AudioService.sources.length > 0
                    text: "INPUT DEVICES"
                    color: Theme.fgDim
                    font.family: Theme.bodyFont
                    font.pixelSize: 10
                    font.weight: Font.Bold
                    font.letterSpacing: 0.8
                    topPadding: 6
                }

                Repeater {
                    model: AudioService.sources

                    delegate: Rectangle {
                        required property var modelData
                        readonly property bool isDefault: AudioService.defaultSource && modelData.id === AudioService.defaultSource.id

                        width: audioContentCol.width
                        height: 38
                        radius: 12
                        color: isDefault
                            ? Theme.accent
                            : (srcHover.hovered ? Theme.surfaceHover : Theme.surface)

                        Behavior on color { ColorAnimation { duration: Motion.fast } }

                        Row {
                            anchors.fill: parent
                            anchors.leftMargin: 12
                            anchors.rightMargin: 12
                            spacing: 10

                            NihiraIcon {
                                anchors.verticalCenter: parent.verticalCenter
                                name: "mic"
                                size: 14
                                color: isDefault ? Theme.accentText : Theme.fgMuted
                            }

                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                width: parent.width - 26
                                text: AudioService.nodeLabel(modelData)
                                textFormat: Text.PlainText
                                color: isDefault ? Theme.accentText : Theme.fg
                                font.family: Theme.bodyFont
                                font.pixelSize: Theme.fontSizeSm
                                font.weight: isDefault ? Font.DemiBold : Font.Medium
                                elide: Text.ElideRight
                            }
                        }

                        HoverHandler { id: srcHover }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: AudioService.setDefaultSource(modelData)
                        }
                    }
                }

                // Active Per-App Streams (only shown when apps are actively playing audio)
                Text {
                    visible: AudioService.streams.length > 0
                    text: "APPLICATIONS"
                    color: Theme.fgDim
                    font.family: Theme.bodyFont
                    font.pixelSize: 10
                    font.weight: Font.Bold
                    font.letterSpacing: 0.8
                    topPadding: 6
                }

                Repeater {
                    model: AudioService.streams

                    delegate: Rectangle {
                        required property var modelData
                        readonly property real appVol: (modelData.ready && modelData.audio && !isNaN(modelData.audio.volume))
                            ? Math.max(0, Math.min(1, modelData.audio.volume))
                            : 0
                        readonly property bool appMuted: (modelData.ready && modelData.audio) ? !!modelData.audio.muted : false

                        width: audioContentCol.width
                        height: 50
                        radius: 12
                        color: Theme.surface

                        Column {
                            anchors.fill: parent
                            anchors.leftMargin: 12
                            anchors.rightMargin: 12
                            anchors.topMargin: 8
                            anchors.bottomMargin: 8
                            spacing: 6

                            Item {
                                width: parent.width
                                height: 14

                                Text {
                                    anchors.left: parent.left
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: parent.width - 44
                                    text: AudioService.nodeLabel(modelData)
                                    textFormat: Text.PlainText
                                    color: Theme.fg
                                    font.family: Theme.bodyFont
                                    font.pixelSize: Theme.fontSizeXs + 1
                                    font.weight: Font.Medium
                                    elide: Text.ElideRight
                                }

                                Text {
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: appMuted ? "Muted" : Math.round(appVol * 100) + "%"
                                    color: Theme.fgDim
                                    font.family: Theme.bodyFont
                                    font.pixelSize: Theme.fontSizeXs
                                    font.weight: Font.DemiBold
                                }
                            }

                            Rectangle {
                                id: appTrack
                                width: parent.width
                                height: 14
                                radius: 7
                                color: Qt.rgba(0, 0, 0, Theme.isLight ? 0.12 : 0.40)
                                clip: true

                                Rectangle {
                                    anchors.left: parent.left
                                    anchors.top: parent.top
                                    anchors.bottom: parent.bottom
                                    width: Math.max(14, parent.width * (appMuted ? 0 : appVol))
                                    radius: 7
                                    color: appMuted ? Theme.surfaceHover : Theme.accent
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                                    cursorShape: Qt.PointingHandCursor
                                    onPressed: mouse => {
                                        if (mouse.button === Qt.RightButton) {
                                            AudioService.toggleNodeMute(modelData)
                                        } else {
                                            AudioService.setNodeVolume(modelData, mouse.x / Math.max(1, appTrack.width))
                                        }
                                    }
                                    onPositionChanged: mouse => {
                                        if (pressed && (mouse.buttons & Qt.LeftButton)) {
                                            AudioService.setNodeVolume(modelData, mouse.x / Math.max(1, appTrack.width))
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
