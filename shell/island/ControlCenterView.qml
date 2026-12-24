import QtQuick
import "../core"
import "../services"
import "../components"

// Spacious, pure flat Control Center matching the video's clean margins and zero inner borders
Item {
    id: root

    required property string bootTimeText
    signal openSettingsRequested()

    property bool audioMixerExpanded: false

    readonly property int layoutWidth: 436
    readonly property bool active: IslandState.mode === "controlCenter"
    readonly property bool settled: active && opacity > 0.94
    readonly property int contentHeight: mainStack.implicitHeight + 40
    readonly property int targetContentHeight: contentHeight
        + (soundCard.targetHeight - soundCard.implicitHeight)
        + (notifCard.targetHeight - notifCard.height)

    width: layoutWidth
    implicitHeight: contentHeight
    height: contentHeight
    opacity: active ? 1.0 : 0.0
    visible: opacity > 0.01

    onActiveChanged: {
        if (!active) audioMixerExpanded = false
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

    Column {
        id: mainStack
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: 20
        spacing: 12

        // 1. Header Row (Left side reserved for SharedClock gliding in at x:22, y:20)
        Item {
            width: parent.width
            height: 24

            Row {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: 10

                // Auto-detected laptop battery readout (hidden on desktops)
                Row {
                    visible: SystemService.showBattery
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 6

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: SystemService.batteryStatusLabel
                        color: Theme.fgMuted
                        font.family: Theme.bodyFont
                        font.pixelSize: Theme.fontSizeXs
                        font.weight: Font.Medium
                    }

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: SystemService.batteryPercent + "%"
                        color: Theme.fg
                        font.family: Theme.bodyFont
                        font.pixelSize: Theme.fontSizeSm
                        font.weight: Font.DemiBold
                    }

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: SystemService.batteryCharging ? "\uf0e7" : "\uf240"
                        color: SystemService.batteryCharging ? Theme.green : Theme.fg
                        font.family: Theme.iconFont
                        font.pixelSize: 13
                    }
                }

                // Quiet flat settings icon button (borderless)
                Rectangle {
                    width: 26
                    height: 26
                    radius: 13
                    anchors.verticalCenter: parent.verticalCenter
                    color: ccGearHover.hovered ? Theme.surfaceHover : "transparent"

                    Behavior on color {
                        ColorAnimation { duration: Motion.fast }
                    }

                    Text {
                        anchors.centerIn: parent
                        text: "\uf013"
                        color: ccGearHover.hovered ? Theme.fg : Theme.fgMuted
                        font.family: Theme.iconFont
                        font.pixelSize: 13
                    }

                    HoverHandler { id: ccGearHover }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.openSettingsRequested()
                    }
                }
            }
        }

        // 2. 2x2 Flat Quick Toggle Grid
        Grid {
            width: parent.width
            columns: 2
            columnSpacing: 10
            rowSpacing: 10

            readonly property real tileW: Math.floor((width - columnSpacing) / 2)

            FlatToggleTile {
                width: parent.tileW
                icon: SystemService.networkIsWiredOnly ? "\uf0e8" : "\uf1eb"
                title: SystemService.networkTitle
                subtitle: SystemService.networkSubtitle
                active: SystemService.networkActive
                available: SystemService.hasWifiHardware || SystemService.wiredConnected
                onClicked: SystemService.toggleNetwork()
            }

            FlatToggleTile {
                width: parent.tileW
                icon: "\uf186"
                title: "Focus"
                subtitle: SystemService.focusActive ? "On" : "Off"
                active: SystemService.focusActive
                onClicked: SystemService.toggleFocus()
            }

            FlatToggleTile {
                width: parent.tileW
                icon: "\uf294"
                title: "Bluetooth"
                subtitle: SystemService.btSubtitle
                active: SystemService.btEnabled
                available: SystemService.hasBluetooth
                onClicked: SystemService.toggleBluetooth()
            }

            FlatToggleTile {
                width: parent.tileW
                icon: "\uf185"
                title: "Night Light"
                subtitle: SystemService.nightLightSubtitle
                active: SystemService.nightLightActive
                onClicked: SystemService.toggleNightLight()
                onScrolled: delta => {
                    const nextTemp = Math.max(2500, Math.min(6500, Config.controlCenter.nightLightTemp + delta * 250))
                    Config.controlCenter.nightLightTemp = nextTemp
                    if (SystemService.nightLightActive) {
                        SystemService.setNightLight(true)
                    }
                }
            }
        }

        // 3. Display Brightness Slider Card (auto-hidden on desktops without backlight)
        FlatSliderCard {
            visible: SystemService.showBrightness
            width: parent.width
            title: "Display"
            icon: "\uf185"
            value: SystemService.brightness
            animateValue: root.settled
            onMoved: v => SystemService.setBrightness(v)
        }

        // 4. Sound Slider Card + Expandable Inline PipeWire Audio Mixer
        FlatSliderCard {
            id: soundCard
            width: parent.width
            title: "Sound"
            icon: {
                if (AudioService.muted || AudioService.volume <= 0.001) return "\uf026"
                if (AudioService.volume < 0.45) return "\uf027"
                return "\uf028"
            }
            value: AudioService.volume
            muted: AudioService.muted
            expandable: true
            expanded: root.audioMixerExpanded
            animateValue: root.settled
            onMoved: v => AudioService.setVolume(v)
            onIconClicked: AudioService.toggleMute()
            onToggleExpanded: root.audioMixerExpanded = !root.audioMixerExpanded

            // Inline Mixer Drawer Content
            Rectangle {
                width: parent.width
                height: 1
                color: Qt.rgba(1, 1, 1, Theme.isLight ? 0.10 : 0.07)
            }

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

                    width: parent.width
                    height: 32
                    radius: 10
                    color: {
                        if (isDefault) return Theme.accent
                        if (sinkHover.hovered) return Theme.surfaceHover
                        return Theme.surfaceElevated
                    }

                    Behavior on color { ColorAnimation { duration: Motion.fast } }

                    Row {
                        anchors.fill: parent
                        anchors.leftMargin: 10
                        anchors.rightMargin: 10
                        spacing: 8

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "\uf025"
                            color: isDefault ? Theme.accentText : Theme.fgMuted
                            font.family: Theme.iconFont
                            font.pixelSize: 11
                        }

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width - 24
                            text: AudioService.nodeLabel(modelData)
                            color: isDefault ? Theme.accentText : Theme.fg
                            font.family: Theme.bodyFont
                            font.pixelSize: Theme.fontSizeXs + 1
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

            // Active Per-App Streams (only shown when apps are actively playing audio)
            Text {
                visible: AudioService.streams.length > 0
                text: "APPLICATIONS"
                color: Theme.fgDim
                font.family: Theme.bodyFont
                font.pixelSize: 10
                font.weight: Font.Bold
                font.letterSpacing: 0.8
                topPadding: 4
            }

            Repeater {
                model: AudioService.streams

                delegate: Column {
                    required property var modelData
                    readonly property real appVol: modelData.audio ? Math.max(0, Math.min(1, modelData.audio.volume || 0)) : 0
                    readonly property bool appMuted: modelData.audio ? !!modelData.audio.muted : false

                    width: parent.width
                    spacing: 4

                    Item {
                        width: parent.width
                        height: 16

                        Text {
                            anchors.left: parent.left
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width - 42
                            text: AudioService.nodeLabel(modelData)
                            color: Theme.fgMuted
                            font.family: Theme.bodyFont
                            font.pixelSize: Theme.fontSizeXs
                            font.weight: Font.Medium
                            elide: Text.ElideRight
                        }

                        Text {
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            text: appMuted ? "Muted" : Math.round(appVol * 100) + "%"
                            color: Theme.fgDim
                            font.family: Theme.monoFont
                            font.pixelSize: 10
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

        // 5. Live Notifications Feed Card
        Rectangle {
            id: notifCard
            readonly property int targetHeight: NotificationService.count === 0
                ? 124
                : Math.min(264, notifCol.implicitHeight + 28)
            width: parent.width
            height: targetHeight
            radius: Theme.radiusMedium + 2
            color: Theme.surface
            clip: true

            Behavior on height {
                enabled: root.settled
                NumberAnimation { duration: Motion.morph; easing.type: Motion.curveExpo }
            }

            // Empty state ("All caught up")
            Column {
                visible: NotificationService.count === 0
                anchors.centerIn: parent
                spacing: 6

                Rectangle {
                    width: 38
                    height: 38
                    radius: 19
                    color: Theme.surfaceElevated
                    anchors.horizontalCenter: parent.horizontalCenter

                    Text {
                        anchors.centerIn: parent
                        text: SystemService.focusActive ? "\uf1f6" : "\uf0f3"
                        color: Theme.fgMuted
                        font.family: Theme.iconFont
                        font.pixelSize: 15
                    }
                }

                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: SystemService.focusActive ? "Focus is on" : "All caught up"
                    color: Theme.fg
                    font.family: Theme.bodyFont
                    font.pixelSize: Theme.fontSizeSm + 1
                    font.weight: Font.DemiBold
                }

                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: SystemService.focusActive
                        ? "Notifications are silenced"
                        : ("Nothing new since " + (NotificationService.lastClearedTime || root.bootTimeText))
                    color: Theme.fgMuted
                    font.family: Theme.bodyFont
                    font.pixelSize: Theme.fontSizeXs
                    font.weight: Font.Medium
                }
            }

            // Populated notification list
            Column {
                id: notifCol
                visible: NotificationService.count > 0
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 14
                spacing: 10

                // Header: Notifications count + Clear all
                Item {
                    width: parent.width
                    height: 20

                    Text {
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        text: "Notifications (" + NotificationService.count + ")"
                        color: Theme.fg
                        font.family: Theme.bodyFont
                        font.pixelSize: Theme.fontSizeSm
                        font.weight: Font.DemiBold
                    }

                    Text {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        text: "Clear all"
                        color: clearHover.hovered ? Theme.fg : Theme.accent
                        font.family: Theme.bodyFont
                        font.pixelSize: Theme.fontSizeXs + 1
                        font.weight: Font.Medium

                        HoverHandler { id: clearHover }
                        MouseArea {
                            anchors.fill: parent
                            anchors.margins: -4
                            cursorShape: Qt.PointingHandCursor
                            onClicked: NotificationService.clearAll()
                        }
                    }
                }

                Flickable {
                    width: parent.width
                    height: Math.min(204, notifListCol.implicitHeight)
                    contentHeight: notifListCol.implicitHeight
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds

                    Column {
                        id: notifListCol
                        width: parent.width
                        spacing: 8

                        Repeater {
                            model: NotificationService.items

                            delegate: Rectangle {
                                required property var modelData

                                width: parent.width
                                height: itemInner.implicitHeight + 20
                                radius: 14
                                color: rowHover.hovered ? Theme.surfaceHover : Theme.surfaceElevated

                                Behavior on color { ColorAnimation { duration: Motion.fast } }

                                HoverHandler { id: rowHover }
                                MouseArea {
                                    anchors.fill: parent
                                    acceptedButtons: Qt.RightButton
                                    onClicked: NotificationService.dismissEntry(modelData)
                                }

                                Column {
                                    id: itemInner
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.top: parent.top
                                    anchors.margins: 10
                                    spacing: 3

                                    Item {
                                        width: parent.width
                                        height: 16

                                        Text {
                                            anchors.left: parent.left
                                            anchors.right: itemTime.left
                                            anchors.rightMargin: 8
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: modelData.summary
                                            textFormat: Text.PlainText
                                            color: Theme.fg
                                            font.family: Theme.bodyFont
                                            font.pixelSize: Theme.fontSizeSm
                                            font.weight: Font.DemiBold
                                            elide: Text.ElideRight
                                        }

                                        Text {
                                            id: itemTime
                                            anchors.right: closeBtn.left
                                            anchors.rightMargin: 8
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: modelData.time
                                            color: Theme.fgDim
                                            font.family: Theme.bodyFont
                                            font.pixelSize: Theme.fontSizeXs
                                            font.weight: Font.Medium
                                        }

                                        Text {
                                            id: closeBtn
                                            anchors.right: parent.right
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: "\uf00d"
                                            color: closeHover.hovered ? Theme.fg : Theme.fgDim
                                            font.family: Theme.iconFont
                                            font.pixelSize: 10
                                            opacity: rowHover.hovered ? 1.0 : 0.45

                                            HoverHandler { id: closeHover }
                                            MouseArea {
                                                anchors.fill: parent
                                                anchors.margins: -5
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: NotificationService.dismissEntry(modelData)
                                            }
                                        }
                                    }

                                    Text {
                                        visible: modelData.body !== ""
                                        width: parent.width
                                        text: modelData.body
                                        textFormat: Text.PlainText
                                        color: Theme.fgMuted
                                        font.family: Theme.bodyFont
                                        font.pixelSize: Theme.fontSizeXs + 1
                                        font.weight: Font.Medium
                                        wrapMode: Text.WordWrap
                                        maximumLineCount: 2
                                        elide: Text.ElideRight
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
