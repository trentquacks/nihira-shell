import QtQuick
import "../../core"
import "../../services"
import "../../components"

// Page 1 of Control Center: Header (SharedClock space + Battery + Settings), 2x2 split-hit toggles,
// optional Display Brightness card, unified Sound & Mic card, and live Notifications feed.
Item {
    id: root

    required property string bootTimeText
    required property bool shown
    required property bool settled
    required property bool animatePages
    property int layoutWidth: 436

    signal openSettingsRequested()
    signal openSubpage(string page)

    readonly property int targetHeight: upperMainStack.implicitHeight + 12 + notifCard.stableTargetHeight + 40

    width: layoutWidth
    height: targetHeight
    x: -14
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

    // Upper static controls (isolated from notifCard so animating notifCard.height NEVER retriggers targetHeight)
    Column {
        id: upperMainStack
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.leftMargin: 20
        anchors.rightMargin: 20
        anchors.topMargin: 20
        spacing: 12

        // 1. Header Row (Left side reserved for SharedClock gliding in at x:22, y:21)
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

                    NihiraIcon {
                        anchors.verticalCenter: parent.verticalCenter
                        name: SystemService.batteryCharging ? "bolt" : "battery"
                        size: 15
                        color: SystemService.batteryCharging ? Theme.green : Theme.fg
                    }
                }

                // Quiet flat settings icon button (borderless)
                Rectangle {
                    width: 26
                    height: 26
                    radius: 13
                    anchors.verticalCenter: parent.verticalCenter
                    color: ccGearHover.hovered ? Theme.surfaceHover : "transparent"

                    Behavior on color { ColorAnimation { duration: Motion.fast } }

                    NihiraIcon {
                        anchors.centerIn: parent
                        name: "settings"
                        size: 15
                        color: ccGearHover.hovered ? Theme.fg : Theme.fgMuted

                        Behavior on color { ColorAnimation { duration: Motion.fast } }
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

        // 2. 2x2 Flat Quick Toggle Grid (Wi-Fi & Bluetooth have split-hit disc toggle + drill-down)
        Grid {
            width: parent.width
            columns: 2
            columnSpacing: 10
            rowSpacing: 10

            readonly property real tileW: Math.floor((width - columnSpacing) / 2)

            FlatToggleTile {
                width: parent.tileW
                icon: SystemService.networkIsWiredOnly ? "wired" : "wifi"
                title: SystemService.networkTitle
                subtitle: SystemService.networkSubtitle
                active: SystemService.networkActive
                available: SystemService.hasWifiHardware || SystemService.wiredConnected
                drillable: SystemService.hasWifiHardware
                onClicked: SystemService.toggleNetwork()
                onDrillClicked: root.openSubpage("wifi")
            }

            FlatToggleTile {
                width: parent.tileW
                icon: "moon"
                title: "Focus"
                subtitle: SystemService.focusActive ? "On" : "Off"
                active: SystemService.focusActive
                onClicked: SystemService.toggleFocus()
            }

            FlatToggleTile {
                width: parent.tileW
                icon: "bluetooth"
                title: "Bluetooth"
                subtitle: SystemService.btSubtitle
                active: SystemService.btEnabled
                available: SystemService.hasBluetooth
                drillable: SystemService.hasBluetooth
                onClicked: SystemService.toggleBluetooth()
                onDrillClicked: root.openSubpage("bt")
            }

            FlatToggleTile {
                width: parent.tileW
                icon: "sun"
                title: "Night Light"
                subtitle: SystemService.nightLightSubtitle
                active: SystemService.nightLightActive
                onClicked: SystemService.toggleNightLight()
                onScrolled: delta => {
                    const nextTemp = Math.max(2500, Math.min(6500, Config.controlCenter.nightLightTemp + delta * 250))
                    Config.controlCenter.nightLightTemp = nextTemp
                }
            }
        }

        // 3. Display Brightness Slider Card (auto-hidden on desktops without backlight)
        Rectangle {
            visible: SystemService.showBrightness
            width: parent.width
            radius: Theme.radiusMedium + 2
            color: Theme.surface
            implicitHeight: brightnessSlider.implicitHeight + 28
            height: implicitHeight

            FlatPillSlider {
                id: brightnessSlider
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 14
                title: "Display"
                icon: "sun"
                value: SystemService.brightness
                interactiveIcon: false
                animateValue: root.settled && root.shown
                onMoved: v => SystemService.setBrightness(v)
            }
        }

        // 4. Unified Flat Audio Card (Sound + Microphone stacked cleanly, '>' drills into Audio Devices)
        Rectangle {
            width: parent.width
            radius: Theme.radiusMedium + 2
            color: Theme.surface
            implicitHeight: audioCardCol.implicitHeight + 28
            height: implicitHeight

            Column {
                id: audioCardCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 14
                spacing: 12

                FlatPillSlider {
                    width: parent.width
                    title: "Sound"
                    deviceLabel: AudioService.sinkName
                    icon: {
                        if (AudioService.muted || AudioService.volume <= 0.001) return "volume-mute"
                        if (AudioService.volume < 0.45) return "volume-low"
                        return "volume-high"
                    }
                    value: AudioService.volume
                    muted: AudioService.muted
                    showChevron: true
                    animateValue: root.settled && root.shown
                    onMoved: v => AudioService.setVolume(v)
                    onIconClicked: AudioService.toggleMute()
                    onChevronClicked: root.openSubpage("audio")
                }

                FlatPillSlider {
                    visible: AudioService.hasMic || AudioService.sources.length > 0
                    width: parent.width
                    title: "Mic"
                    deviceLabel: AudioService.sourceName
                    icon: AudioService.micMuted ? "mic-off" : "mic"
                    value: AudioService.micVolume
                    muted: AudioService.micMuted
                    mutedDanger: true
                    compact: true
                    showChevron: false
                    animateValue: root.settled && root.shown
                    onMoved: v => AudioService.setMicVolume(v)
                    onIconClicked: AudioService.toggleMicMute()
                }
            }
        }
    }

    // 5. Live Notifications Feed Card (anchored directly below upperMainStack -> zero height feedback loop)
    Rectangle {
        id: notifCard
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: 20
        anchors.rightMargin: 20
        anchors.top: upperMainStack.bottom
        anchors.topMargin: 12

        // Latched via Qt.callLater so Repeater delegate rebuilds never dip implicitHeight to 0
        // for 1 frame (eliminating the 2-step shrink-then-grow hiccup when a notification arrives)
        property int stableTargetHeight: 116
        property bool _syncQueued: false

        function scheduleHeightSync() {
            if (_syncQueued) return
            _syncQueued = true
            Qt.callLater(function() {
                notifCard._syncQueued = false
                if (NotificationService.count === 0) {
                    notifCard.stableTargetHeight = 116
                } else if (notifListCol.implicitHeight > 0) {
                    notifCard.stableTargetHeight = Math.min(248, 20 + 10 + Math.min(188, notifListCol.implicitHeight) + 28)
                }
            })
        }

        Component.onCompleted: scheduleHeightSync()

        Connections {
            target: NotificationService
            function onItemsChanged() {
                notifCard.scheduleHeightSync()
            }
        }

        height: stableTargetHeight
        radius: Theme.radiusMedium + 2
        color: Theme.surface
        clip: true

        Behavior on height {
            enabled: root.settled && root.shown
            NumberAnimation { duration: Motion.morph; easing.type: Motion.curveExpo }
        }

        // Empty state ("All caught up")
        Column {
            opacity: NotificationService.count === 0 ? 1.0 : 0.0
            visible: opacity > 0.01
            anchors.centerIn: parent
            spacing: 5

            Behavior on opacity {
                enabled: root.settled && root.shown
                NumberAnimation { duration: Motion.fast; easing.type: Motion.curveOut }
            }

            Rectangle {
                width: 36
                height: 36
                radius: 18
                color: Theme.surfaceElevated
                anchors.horizontalCenter: parent.horizontalCenter

                NihiraIcon {
                    anchors.centerIn: parent
                    name: SystemService.focusActive ? "bell-off" : "bell"
                    size: 16
                    color: Theme.fgMuted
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
            opacity: NotificationService.count > 0 ? 1.0 : 0.0
            visible: NotificationService.count > 0 || opacity > 0.01
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 14
            spacing: 10

            Behavior on opacity {
                enabled: root.settled && root.shown
                NumberAnimation { duration: Motion.fast; easing.type: Motion.curveOut }
            }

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
                height: Math.min(188, notifListCol.implicitHeight)
                contentHeight: notifListCol.implicitHeight
                clip: true
                boundsBehavior: Flickable.StopAtBounds

                Column {
                    id: notifListCol
                    width: parent.width
                    spacing: 8

                    onImplicitHeightChanged: notifCard.scheduleHeightSync()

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

                                    NihiraIcon {
                                        id: closeBtn
                                        anchors.right: parent.right
                                        anchors.verticalCenter: parent.verticalCenter
                                        name: "close"
                                        size: 11
                                        color: closeHover.hovered ? Theme.fg : Theme.fgDim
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
