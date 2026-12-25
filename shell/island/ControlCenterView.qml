import QtQuick
import "../core"
import "../services"
import "controlcenter"

// Layout 1 — Drill-Down Control Center Coordinator (436px):
// Orchestrates Main / Wi-Fi / Bluetooth / Audio subpages, Escape navigation,
// hardware scanner lifecycle, and synchronized capsule height morphing.
Item {
    id: root

    required property string bootTimeText
    signal openSettingsRequested()

    // Active view inside Control Center: "main" | "wifi" | "bt" | "audio"
    property string activePage: "main"

    readonly property int layoutWidth: 436
    readonly property bool active: IslandState.mode === "controlCenter"
    readonly property bool settled: active && opacity > 0.94
    readonly property bool animatePages: active && opacity > 0.40

    readonly property int targetContentHeight: {
        if (activePage === "wifi") return wifiPage.targetHeight
        if (activePage === "bt") return btPage.targetHeight
        if (activePage === "audio") return audioPage.targetHeight
        return mainPage.targetHeight
    }

    function openSubpage(page) {
        wifiPage.clearPasswordPrompt()
        activePage = page || "main"
    }

    function goBack() {
        if (wifiPage.passwordPromptOpen) {
            wifiPage.clearPasswordPrompt()
            root.forceActiveFocus()
            return
        }
        if (activePage !== "main") {
            activePage = "main"
            root.forceActiveFocus()
        }
    }

    function _syncScanners() {
        const wantWifi = root.active && root.activePage === "wifi" && SystemService.wifiEnabled
        SystemService.setWifiScanning(wantWifi)
        if (!(root.active && root.activePage === "bt" && SystemService.btEnabled)) {
            SystemService.setBtDiscovering(false)
        }
    }

    width: layoutWidth
    implicitHeight: targetContentHeight
    height: targetContentHeight
    opacity: 0.0
    visible: active || opacity > 0.01
    focus: active
    clip: true
    state: active ? "active" : ""

    // Parallel height morph with islandContainer when switching subpages or clearing notifications
    Behavior on height {
        enabled: root.animatePages
        NumberAnimation { duration: Motion.morph; easing.type: Motion.curveExpo }
    }

    onActivePageChanged: {
        wifiPage.clearPasswordPrompt()
        wifiPage.resetScroll()
        btPage.resetScroll()
        audioPage.resetScroll()
        _syncScanners()
    }

    onActiveChanged: {
        if (active) {
            forceActiveFocus()
            focusTimer.restart()
            _syncScanners()
        } else {
            focus = false
            wifiPage.clearPasswordPrompt()
            SystemService.setWifiScanning(false)
            SystemService.setBtDiscovering(false)
        }
    }

    onVisibleChanged: {
        // Reset subpage silently AFTER exit fade finishes so closing from a subpage never flashes Main
        if (!visible && !active) {
            activePage = "main"
            wifiPage.clearPasswordPrompt()
        }
    }

    Connections {
        target: SystemService
        function onWifiEnabledChanged() { root._syncScanners() }
        function onBtEnabledChanged() { root._syncScanners() }
    }

    Timer {
        id: focusTimer
        interval: 20
        repeat: false
        onTriggered: {
            if (root.active && !wifiPage.passwordInputFocused) {
                root.forceActiveFocus()
            }
        }
    }

    Keys.onPressed: event => {
        if (!root.active) return
        if (event.key === Qt.Key_Escape) {
            if (wifiPage.passwordPromptOpen || root.activePage !== "main") {
                root.goBack()
            } else {
                IslandState.close()
            }
            event.accepted = true
        }
    }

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

    ControlCenterMainPage {
        id: mainPage
        layoutWidth: root.layoutWidth
        bootTimeText: root.bootTimeText
        shown: root.activePage === "main"
        settled: root.settled
        animatePages: root.animatePages
        onOpenSettingsRequested: root.openSettingsRequested()
        onOpenSubpage: page => root.openSubpage(page)
    }

    ControlCenterWifiPage {
        id: wifiPage
        layoutWidth: root.layoutWidth
        panelActive: root.active
        shown: root.activePage === "wifi"
        animatePages: root.animatePages
        onBackRequested: root.goBack()
        onFocusParentRequested: root.forceActiveFocus()
    }

    ControlCenterBluetoothPage {
        id: btPage
        layoutWidth: root.layoutWidth
        panelActive: root.active
        shown: root.activePage === "bt"
        animatePages: root.animatePages
        onBackRequested: root.goBack()
    }

    ControlCenterAudioPage {
        id: audioPage
        layoutWidth: root.layoutWidth
        shown: root.activePage === "audio"
        animatePages: root.animatePages
        onBackRequested: root.goBack()
    }
}
