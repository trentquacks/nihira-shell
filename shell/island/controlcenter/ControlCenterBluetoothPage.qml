import QtQuick
import Quickshell.Bluetooth
import "../../core"
import "../../services"
import "../../components"

// Page 3 of Control Center: Bluetooth Device Picker (scan, pair, connect, battery readout)
Item {
    id: root

    required property bool panelActive
    required property bool shown
    required property bool animatePages
    property int layoutWidth: 436

    signal backRequested()

    readonly property int targetHeight: Math.max(220, btStack.implicitHeight + 40)

    function resetScroll() {
        btFlickable.contentY = 0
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
        id: btStack
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: 20
        spacing: 12

        // Subpage Header: <- Bluetooth  |  Discover + Power Switch
        Item {
            width: parent.width
            height: 26

            Rectangle {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                height: 28
                width: btBackRow.implicitWidth + 12
                radius: 10
                color: btBackHover.hovered ? Theme.surfaceHover : "transparent"

                Behavior on color { ColorAnimation { duration: Motion.fast } }

                Row {
                    id: btBackRow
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
                        text: "Bluetooth"
                        color: Theme.fg
                        font.family: Theme.displayFont
                        font.pixelSize: Theme.fontSizeMd + 1
                        font.weight: Font.DemiBold
                    }
                }

                HoverHandler { id: btBackHover }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.backRequested()
                }
            }

            Row {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: 8

                // Scan toggle
                Rectangle {
                    visible: SystemService.btEnabled
                    width: 26
                    height: 26
                    radius: 13
                    anchors.verticalCenter: parent.verticalCenter
                    color: btScanHover.hovered ? Theme.surfaceHover : "transparent"

                    Behavior on color { ColorAnimation { duration: Motion.fast } }

                    NihiraIcon {
                        anchors.centerIn: parent
                        name: "refresh"
                        size: 13
                        color: SystemService.btDiscovering ? Theme.accent : Theme.fgMuted

                        RotationAnimation on rotation {
                            running: root.panelActive && root.shown && SystemService.btDiscovering
                            from: 0
                            to: 360
                            duration: 1100
                            loops: Animation.Infinite
                        }
                    }

                    HoverHandler { id: btScanHover }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: SystemService.setBtDiscovering(!SystemService.btDiscovering)
                    }
                }

                // Flat borderless Bluetooth power switch
                Rectangle {
                    width: 38
                    height: 22
                    radius: 11
                    anchors.verticalCenter: parent.verticalCenter
                    color: SystemService.btEnabled ? Theme.accent : Theme.surfaceElevated

                    Behavior on color { ColorAnimation { duration: Motion.fast } }

                    Rectangle {
                        width: 16
                        height: 16
                        radius: 8
                        anchors.verticalCenter: parent.verticalCenter
                        x: SystemService.btEnabled ? 19 : 3
                        color: SystemService.btEnabled ? Theme.accentText : Theme.fg

                        Behavior on x { NumberAnimation { duration: Motion.fast; easing.type: Motion.curveExpo } }
                    }

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: SystemService.toggleBluetooth()
                    }
                }
            }
        }

        // Bluetooth Disabled / Empty State
        Rectangle {
            visible: !SystemService.btEnabled || SystemService.btDevices.length === 0
            width: parent.width
            height: 144
            radius: Theme.radiusMedium + 2
            color: Theme.surface

            Column {
                anchors.centerIn: parent
                spacing: 6

                Rectangle {
                    width: 36
                    height: 36
                    radius: 18
                    color: Theme.surfaceElevated
                    anchors.horizontalCenter: parent.horizontalCenter

                    NihiraIcon {
                        anchors.centerIn: parent
                        name: "bluetooth"
                        size: 16
                        color: Theme.fgMuted
                    }
                }

                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: !SystemService.btEnabled
                        ? "Bluetooth is off"
                        : (SystemService.btDiscovering ? "Scanning for devices..." : "No devices found")
                    color: Theme.fg
                    font.family: Theme.bodyFont
                    font.pixelSize: Theme.fontSizeSm + 1
                    font.weight: Font.DemiBold
                }

                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: !SystemService.btEnabled
                        ? "Turn Bluetooth on to connect devices"
                        : "Tap the scan icon above to discover nearby devices"
                    color: Theme.fgMuted
                    font.family: Theme.bodyFont
                    font.pixelSize: Theme.fontSizeXs
                    font.weight: Font.Medium
                }
            }
        }

        // Bluetooth Device List (persistent Flickable + Repeater)
        Flickable {
            id: btFlickable
            visible: SystemService.btEnabled && SystemService.btDevices.length > 0
            width: parent.width
            height: Math.min(264, btListCol.implicitHeight)
            contentWidth: width
            contentHeight: btListCol.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            Column {
                id: btListCol
                width: btFlickable.width
                spacing: 6

                Repeater {
                    model: SystemService.btDevices

                    delegate: Rectangle {
                        id: btRow
                        required property var modelData
                        readonly property bool isConn: !!modelData.connected
                        readonly property bool isPaired: !!modelData.paired
                        readonly property bool isBusy: !!modelData.pairing ||
                            modelData.state === BluetoothDeviceState.Connecting ||
                            modelData.state === BluetoothDeviceState.Disconnecting
                        readonly property string label: (modelData.name || modelData.deviceName || modelData.address || "Device").trim()
                        readonly property string batText: modelData.batteryAvailable
                            ? (Math.round(Math.max(0, Math.min(1, modelData.battery || 0)) * 100) + "%")
                            : ""

                        width: btListCol.width
                        height: 46
                        radius: 13
                        color: isConn
                            ? Theme.accent
                            : (btRowHover.hovered ? Theme.surfaceHover : Theme.surface)
                        opacity: (isConn || isPaired || btRowHover.hovered) ? 1.0 : 0.78

                        Behavior on color { ColorAnimation { duration: Motion.fast } }
                        Behavior on opacity { NumberAnimation { duration: Motion.fast } }

                        HoverHandler { id: btRowHover }
                        MouseArea {
                            anchors.fill: parent
                            acceptedButtons: Qt.LeftButton | Qt.RightButton
                            cursorShape: Qt.PointingHandCursor
                            onClicked: mouse => {
                                if (mouse.button === Qt.RightButton) {
                                    if (btRow.isPaired) SystemService.forgetBtDevice(modelData)
                                    return
                                }
                                SystemService.toggleBtDevice(modelData)
                            }
                        }

                        Row {
                            anchors.fill: parent
                            anchors.leftMargin: 12
                            anchors.rightMargin: 12
                            spacing: 10

                            NihiraIcon {
                                anchors.verticalCenter: parent.verticalCenter
                                name: SystemService.btIconFor(modelData)
                                size: 15
                                color: btRow.isConn ? Theme.accentText : Theme.fgMuted
                            }

                            Column {
                                anchors.verticalCenter: parent.verticalCenter
                                width: Math.max(40, parent.width - 15 - 10 - btRightRow.implicitWidth - 14)
                                spacing: 1

                                Text {
                                    width: parent.width
                                    text: btRow.label
                                    textFormat: Text.PlainText
                                    color: btRow.isConn ? Theme.accentText : Theme.fg
                                    font.family: Theme.bodyFont
                                    font.pixelSize: Theme.fontSizeSm
                                    font.weight: Font.DemiBold
                                    elide: Text.ElideRight
                                }

                                Text {
                                    width: parent.width
                                    text: {
                                        if (modelData.pairing) return "Pairing..."
                                        if (modelData.state === BluetoothDeviceState.Connecting) return "Connecting..."
                                        if (modelData.state === BluetoothDeviceState.Disconnecting) return "Disconnecting..."
                                        if (btRow.isConn) return "Connected · Right-click to forget"
                                        if (btRow.isPaired) return "Paired · Click to connect"
                                        return "Available · Click to pair"
                                    }
                                    textFormat: Text.PlainText
                                    color: btRow.isConn
                                        ? Qt.rgba(Theme.accentText.r, Theme.accentText.g, Theme.accentText.b, 0.78)
                                        : Theme.fgMuted
                                    font.family: Theme.bodyFont
                                    font.pixelSize: Theme.fontSizeXs - 1
                                    font.weight: Font.Medium
                                    elide: Text.ElideRight
                                }
                            }

                            Row {
                                id: btRightRow
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 8

                                Text {
                                    visible: btRow.batText !== ""
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: btRow.batText
                                    color: btRow.isConn ? Theme.accentText : Theme.fgMuted
                                    font.family: Theme.bodyFont
                                    font.pixelSize: Theme.fontSizeXs
                                    font.weight: Font.DemiBold
                                }

                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: btRow.isBusy ? "···" : (btRow.isConn ? "Disconnect" : (btRow.isPaired ? "Connect" : "Pair"))
                                    color: btRow.isConn
                                        ? Qt.rgba(Theme.accentText.r, Theme.accentText.g, Theme.accentText.b, 0.85)
                                        : Theme.fgDim
                                    font.family: Theme.bodyFont
                                    font.pixelSize: Theme.fontSizeXs
                                    font.weight: Font.DemiBold
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
