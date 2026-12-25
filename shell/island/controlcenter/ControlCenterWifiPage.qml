import QtQuick
import Quickshell.Networking
import "../../core"
import "../../services"
import "../../components"

// Page 2 of Control Center: Wi-Fi Network Picker + Inline Passphrase Prompt
Item {
    id: root

    required property bool panelActive
    required property bool shown
    required property bool animatePages
    property int layoutWidth: 436

    signal backRequested()
    signal focusParentRequested()

    property var pwTargetNetwork: null
    property bool pwShowPlain: false

    readonly property bool passwordPromptOpen: pwTargetNetwork !== null
    readonly property bool passwordInputFocused: pwInput.activeFocus
    readonly property int targetHeight: Math.max(220, wifiStack.implicitHeight + 40)

    function clearPasswordPrompt() {
        pwTargetNetwork = null
        pwInput.text = ""
        pwShowPlain = false
        pwInput.focus = false
    }

    function resetScroll() {
        wifiFlickable.contentY = 0
    }

    function submitPassword() {
        if (!pwTargetNetwork) return
        const psk = pwInput.text
        if (psk.length === 0) return
        const target = pwTargetNetwork
        clearPasswordPrompt()
        SystemService.connectWifi(target, psk)
        root.focusParentRequested()
    }

    Connections {
        target: SystemService
        function onWifiEnabledChanged() {
            if (!SystemService.wifiEnabled) {
                root.clearPasswordPrompt()
            }
        }
    }

    Timer {
        id: pwFocusTimer
        interval: 20
        repeat: false
        onTriggered: {
            if (root.panelActive && root.pwTargetNetwork !== null) {
                pwInput.forceActiveFocus()
            }
        }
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
        id: wifiStack
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: 20
        spacing: 12

        // Subpage Header: <- Wi-Fi  |  Rescan + Power Toggle
        Item {
            width: parent.width
            height: 26

            Rectangle {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                height: 28
                width: wifiBackRow.implicitWidth + 12
                radius: 10
                color: wifiBackHover.hovered ? Theme.surfaceHover : "transparent"

                Behavior on color { ColorAnimation { duration: Motion.fast } }

                Row {
                    id: wifiBackRow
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
                        text: "Wi-Fi"
                        color: Theme.fg
                        font.family: Theme.displayFont
                        font.pixelSize: Theme.fontSizeMd + 1
                        font.weight: Font.DemiBold
                    }
                }

                HoverHandler { id: wifiBackHover }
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

                // Rescan button
                Rectangle {
                    visible: SystemService.wifiEnabled
                    width: 26
                    height: 26
                    radius: 13
                    anchors.verticalCenter: parent.verticalCenter
                    color: wifiScanHover.hovered ? Theme.surfaceHover : "transparent"

                    Behavior on color { ColorAnimation { duration: Motion.fast } }

                    NihiraIcon {
                        id: wifiScanIcon
                        anchors.centerIn: parent
                        name: "refresh"
                        size: 13
                        color: SystemService.wifiScanning ? Theme.accent : Theme.fgMuted

                        RotationAnimation on rotation {
                            running: root.panelActive && root.shown && SystemService.wifiScanning
                            from: 0
                            to: 360
                            duration: 1100
                            loops: Animation.Infinite
                        }
                    }

                    HoverHandler { id: wifiScanHover }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: SystemService.setWifiScanning(!SystemService.wifiScanning)
                    }
                }

                // Flat borderless Wi-Fi power pill switch
                Rectangle {
                    width: 38
                    height: 22
                    radius: 11
                    anchors.verticalCenter: parent.verticalCenter
                    color: SystemService.wifiEnabled ? Theme.accent : Theme.surfaceElevated

                    Behavior on color { ColorAnimation { duration: Motion.fast } }

                    Rectangle {
                        width: 16
                        height: 16
                        radius: 8
                        anchors.verticalCenter: parent.verticalCenter
                        x: SystemService.wifiEnabled ? 19 : 3
                        color: SystemService.wifiEnabled ? Theme.accentText : Theme.fg

                        Behavior on x { NumberAnimation { duration: Motion.fast; easing.type: Motion.curveExpo } }
                    }

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: SystemService.toggleNetwork()
                    }
                }
            }
        }

        // Wi-Fi Disabled / Empty State
        Rectangle {
            visible: !SystemService.wifiEnabled || SystemService.wifiNetworks.length === 0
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
                        name: "wifi"
                        size: 16
                        color: Theme.fgMuted
                    }
                }

                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: !SystemService.wifiEnabled ? "Wi-Fi is off" : "Scanning for networks..."
                    color: Theme.fg
                    font.family: Theme.bodyFont
                    font.pixelSize: Theme.fontSizeSm + 1
                    font.weight: Font.DemiBold
                }

                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: !SystemService.wifiEnabled
                        ? "Turn Wi-Fi on to see nearby networks"
                        : "Nearby Wi-Fi access points will appear here"
                    color: Theme.fgMuted
                    font.family: Theme.bodyFont
                    font.pixelSize: Theme.fontSizeXs
                    font.weight: Font.Medium
                }
            }
        }

        // Wi-Fi Network List (persistent Flickable + Repeater -> crash-safe)
        Flickable {
            id: wifiFlickable
            visible: SystemService.wifiEnabled && SystemService.wifiNetworks.length > 0
            width: parent.width
            height: Math.min(256, wifiListCol.implicitHeight)
            contentWidth: width
            contentHeight: wifiListCol.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            Column {
                id: wifiListCol
                width: wifiFlickable.width
                spacing: 6

                Repeater {
                    model: SystemService.wifiNetworks

                    delegate: Rectangle {
                        id: netRow
                        required property var modelData
                        readonly property bool isConn: !!modelData.connected
                        readonly property bool isKnown: !!modelData.known
                        readonly property bool isSecured: SystemService.isWifiSecured(modelData)
                        readonly property bool isBusy: !!modelData.stateChanging || modelData.state === ConnectionState.Connecting
                        readonly property int sigPct: Math.round(Math.max(0, Math.min(1, modelData.signalStrength || 0)) * 100)

                        width: wifiListCol.width
                        height: 46
                        radius: 13
                        color: isConn
                            ? Theme.accent
                            : (netHover.hovered ? Theme.surfaceHover : Theme.surface)
                        opacity: (isConn || isKnown || netHover.hovered) ? 1.0 : 0.78

                        Behavior on color { ColorAnimation { duration: Motion.fast } }
                        Behavior on opacity { NumberAnimation { duration: Motion.fast } }

                        HoverHandler { id: netHover }
                        MouseArea {
                            anchors.fill: parent
                            acceptedButtons: Qt.LeftButton | Qt.RightButton
                            cursorShape: Qt.PointingHandCursor
                            onClicked: mouse => {
                                if (mouse.button === Qt.RightButton) {
                                    if (netRow.isKnown) SystemService.forgetWifi(modelData)
                                    return
                                }
                                if (netRow.isConn) {
                                    SystemService.disconnectWifi(modelData)
                                    root.clearPasswordPrompt()
                                } else if (!netRow.isKnown && netRow.isSecured) {
                                    if (root.pwTargetNetwork === modelData) {
                                        root.clearPasswordPrompt()
                                    } else {
                                        root.pwTargetNetwork = modelData
                                        pwInput.text = ""
                                        root.pwShowPlain = false
                                        pwFocusTimer.restart()
                                    }
                                } else {
                                    root.clearPasswordPrompt()
                                    SystemService.connectWifi(modelData, "")
                                }
                            }
                        }

                        Row {
                            anchors.fill: parent
                            anchors.leftMargin: 12
                            anchors.rightMargin: 12
                            spacing: 10

                            NihiraIcon {
                                anchors.verticalCenter: parent.verticalCenter
                                name: "wifi"
                                size: 15
                                color: netRow.isConn ? Theme.accentText : Theme.fgMuted
                            }

                            Column {
                                anchors.verticalCenter: parent.verticalCenter
                                width: Math.max(40, parent.width - 15 - 10 - sigRow.implicitWidth - 14)
                                spacing: 1

                                Text {
                                    width: parent.width
                                    text: modelData.name
                                    textFormat: Text.PlainText
                                    color: netRow.isConn ? Theme.accentText : Theme.fg
                                    font.family: Theme.bodyFont
                                    font.pixelSize: Theme.fontSizeSm
                                    font.weight: Font.DemiBold
                                    elide: Text.ElideRight
                                }

                                Text {
                                    width: parent.width
                                    text: {
                                        if (netRow.isBusy) return "Connecting..."
                                        if (netRow.isConn) return "Connected · Click to disconnect"
                                        if (netRow.isKnown) return "Saved · Right-click to forget"
                                        return netRow.isSecured ? "Password required" : "Open network"
                                    }
                                    textFormat: Text.PlainText
                                    color: netRow.isConn
                                        ? Qt.rgba(Theme.accentText.r, Theme.accentText.g, Theme.accentText.b, 0.78)
                                        : Theme.fgMuted
                                    font.family: Theme.bodyFont
                                    font.pixelSize: Theme.fontSizeXs - 1
                                    font.weight: Font.Medium
                                    elide: Text.ElideRight
                                }
                            }

                            Row {
                                id: sigRow
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 6

                                NihiraIcon {
                                    visible: netRow.isSecured
                                    anchors.verticalCenter: parent.verticalCenter
                                    name: "lock"
                                    size: 11
                                    color: netRow.isConn ? Theme.accentText : Theme.fgDim
                                }

                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: netRow.sigPct + "%"
                                    color: netRow.isConn ? Theme.accentText : Theme.fgMuted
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

        // Inline Password Prompt Card (appears cleanly when selecting an unknown protected SSID)
        Rectangle {
            visible: root.pwTargetNetwork !== null && SystemService.wifiEnabled
            width: parent.width
            radius: 14
            color: Theme.surface
            implicitHeight: pwCol.implicitHeight + 22
            height: implicitHeight

            Column {
                id: pwCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 11
                spacing: 8

                Item {
                    width: parent.width
                    height: 16

                    Text {
                        anchors.left: parent.left
                        anchors.right: pwCancelBtn.left
                        anchors.rightMargin: 8
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.pwTargetNetwork ? ("Password for " + root.pwTargetNetwork.name) : ""
                        textFormat: Text.PlainText
                        color: Theme.fg
                        font.family: Theme.bodyFont
                        font.pixelSize: Theme.fontSizeXs + 1
                        font.weight: Font.DemiBold
                        elide: Text.ElideRight
                    }

                    NihiraIcon {
                        id: pwCancelBtn
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        name: "close"
                        size: 11
                        color: pwCancelHover.hovered ? Theme.fg : Theme.fgDim

                        HoverHandler { id: pwCancelHover }
                        MouseArea {
                            anchors.fill: parent
                            anchors.margins: -5
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.backRequested()
                        }
                    }
                }

                Row {
                    width: parent.width
                    spacing: 7

                    Rectangle {
                        width: parent.width - joinBtn.width - 7
                        height: 32
                        radius: 10
                        color: Theme.surfaceElevated

                        TextInput {
                            id: pwInput
                            anchors.left: parent.left
                            anchors.right: eyeBtn.left
                            anchors.top: parent.top
                            anchors.bottom: parent.bottom
                            anchors.leftMargin: 10
                            anchors.rightMargin: 6
                            verticalAlignment: TextInput.AlignVCenter
                            echoMode: root.pwShowPlain ? TextInput.Normal : TextInput.Password
                            color: Theme.fg
                            selectionColor: Theme.accent
                            selectedTextColor: Theme.accentText
                            font.family: Theme.bodyFont
                            font.pixelSize: Theme.fontSizeSm
                            font.weight: Font.Medium
                            clip: true

                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.left: parent.left
                                visible: pwInput.text === ""
                                text: "Enter passphrase..."
                                color: Theme.fgDim
                                font.family: Theme.bodyFont
                                font.pixelSize: Theme.fontSizeSm
                                font.weight: Font.Medium
                            }

                            Keys.onPressed: event => {
                                if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                                    root.submitPassword()
                                    event.accepted = true
                                } else if (event.key === Qt.Key_Escape) {
                                    root.backRequested()
                                    event.accepted = true
                                }
                            }
                        }

                        NihiraIcon {
                            id: eyeBtn
                            anchors.right: parent.right
                            anchors.rightMargin: 9
                            anchors.verticalCenter: parent.verticalCenter
                            name: root.pwShowPlain ? "eye-off" : "eye"
                            size: 13
                            color: eyeHover.hovered ? Theme.fg : Theme.fgDim

                            HoverHandler { id: eyeHover }
                            MouseArea {
                                anchors.fill: parent
                                anchors.margins: -5
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.pwShowPlain = !root.pwShowPlain
                            }
                        }
                    }

                    Rectangle {
                        id: joinBtn
                        width: 72
                        height: 32
                        radius: 10
                        color: pwInput.text.length > 0 ? Theme.accent : Theme.surfaceElevated
                        opacity: pwInput.text.length > 0 ? 1.0 : 0.55

                        Behavior on color { ColorAnimation { duration: Motion.fast } }

                        Text {
                            anchors.centerIn: parent
                            text: "Connect"
                            color: pwInput.text.length > 0 ? Theme.accentText : Theme.fgMuted
                            font.family: Theme.bodyFont
                            font.pixelSize: Theme.fontSizeXs + 1
                            font.weight: Font.DemiBold
                        }

                        MouseArea {
                            anchors.fill: parent
                            enabled: pwInput.text.length > 0
                            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                            onClicked: root.submitPassword()
                        }
                    }
                }
            }
        }
    }
}
