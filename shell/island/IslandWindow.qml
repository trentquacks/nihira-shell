import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Wayland
import "../core"
import "../services"
import "../overlays"

PanelWindow {
    id: window

    required property var targetScreen
    signal openSettingsRequested()

    screen: targetScreen

    anchors {
        top: true
        left: true
        right: true
    }

    // Generous invisible canvas so morphing into Control Center + Audio Mixer never resizes the surface
    implicitHeight: 760
    color: "transparent"

    // Optional exclusive zone so tiled windows sit cleanly below the idle pill with a breathing gap.
    // Automatically subtracts Hyprland's general:gaps_out so reserveGap=0px sits truly 0px below the pill.
    exclusionMode: Config.island.reserveSpace ? ExclusionMode.Normal : ExclusionMode.Ignore
    exclusiveZone: Config.island.reserveSpace
        ? Math.max(0, islandContainer.idleHeight + Math.max(0, Config.island.topMargin) + Config.island.reserveGap - HyprlandService.gapsOutTop)
        : 0

    WlrLayershell.namespace: "nihira-shell-island"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: {
        if (IslandState.mode === "launcher" ||
            IslandState.mode === "mediaPlayer" ||
            IslandState.mode === "themePicker" ||
            IslandState.mode === "wallpaperPicker" ||
            IslandState.mode === "powerMenu") {
            return WlrKeyboardFocus.Exclusive
        }
        if (IslandState.mode === "controlCenter") {
            return WlrKeyboardFocus.OnDemand
        }
        return WlrKeyboardFocus.None
    }

    // Click-through everywhere except the floating island (or backdrop when an interactive panel is open)
    mask: Region {
        item: IslandState.isInteractive ? backdropCatcher : pillHitbox
    }

    SystemClock {
        id: sysClock
        precision: SystemClock.Minutes
    }

    // Background pre-cache of active wallpaper in Qt's scenegraph so LockScreen renders Frame 1 with 0ms stall
    Image {
        width: 1
        height: 1
        opacity: 0.0
        visible: true
        asynchronous: true
        cache: true
        source: LockState.wallpaperUrl
    }

    readonly property string formattedTime: Qt.formatDateTime(
        sysClock.date,
        Config.island.clock24h ? "HH:mm" : "h:mm AP"
    )
    readonly property string formattedDate: {
        const fmt = Config.island.dateFormat || "ddd, MMM d"
        // Compact Layout A Hover Bar uses abbreviated weekday & month ("Thu, Dec 24")
        const effectiveFmt = (fmt === "dddd, MMMM d") ? "ddd, MMM d" : fmt
        return Qt.formatDateTime(sysClock.date, effectiveFmt)
    }
    property string bootTimeText: Qt.formatDateTime(new Date(), "HH:mm")

    // Automatic PipeWire volume / mute & Hyprland workspace OSDs
    property bool _audioInitialized: false
    property real _lastAudioVol: -1
    property bool _lastAudioMuted: false
    property int _lastWorkspaceId: -1

    Timer {
        id: audioInitTimer
        interval: 900
        running: true
        repeat: false
        onTriggered: {
            window._lastAudioVol = AudioService.volume
            window._lastAudioMuted = AudioService.muted
            window._lastWorkspaceId = HyprlandService.activeWorkspaceId
            window._audioInitialized = true
        }
    }

    Connections {
        target: AudioService
        function onVolumeChanged() {
            if (!window._audioInitialized) return
            if (Math.abs(AudioService.volume - window._lastAudioVol) < 0.005) return
            window._lastAudioVol = AudioService.volume
            if (IslandState.mode === "idle" || IslandState.mode === "hover" || IslandState.mode === "mediaPlayer" || IslandState.mode === "osd") {
                IslandState.showOsd("volume", "", AudioService.volume, 1400)
            }
        }
        function onMutedChanged() {
            if (!window._audioInitialized) return
            if (AudioService.muted === window._lastAudioMuted) return
            window._lastAudioMuted = AudioService.muted
            if (IslandState.mode === "idle" || IslandState.mode === "hover" || IslandState.mode === "mediaPlayer" || IslandState.mode === "osd") {
                IslandState.showOsd("volume", "", AudioService.volume, 1400)
            }
        }
    }

    Connections {
        target: HyprlandService
        function onActiveWorkspaceIdChanged() {
            if (!window._audioInitialized) return
            if (HyprlandService.activeWorkspaceId === window._lastWorkspaceId) return
            window._lastWorkspaceId = HyprlandService.activeWorkspaceId
            if (HyprlandService.suppressNextOsd) {
                HyprlandService.suppressNextOsd = false
                return
            }
            if (IslandState.mode === "idle" || IslandState.mode === "hover" || IslandState.mode === "mediaPlayer" || IslandState.mode === "osd") {
                IslandState.showOsd("workspace", String(HyprlandService.activeWorkspaceId), -1, 1200)
            }
        }
    }

    // Automatic subtle track-change pulse OSD when song changes in idle mode
    Connections {
        target: MediaService
        function onTrackChanged(trackTitle, trackArtist) {
            if (IslandState.mode === "idle") {
                IslandState.showOsd("media", trackTitle, -1, 2400, trackArtist, MediaService.artUrl)
            }
        }
    }

    // Automatic Caps Lock On/Off OSD when pressed on desktop
    Connections {
        target: SystemService
        function onCapsLockToggled(enabled) {
            if (LockState.locked) return
            if (IslandState.mode === "idle" || IslandState.mode === "hover" || IslandState.mode === "mediaPlayer" || IslandState.mode === "osd") {
                IslandState.showOsd(
                    enabled ? "capslock-on" : "capslock-off",
                    enabled ? "Caps Lock On" : "Caps Lock Off",
                    -1,
                    1200
                )
            }
        }
    }

    // Dismiss on Escape when interactive (views with key handlers handle Escape directly)
    Shortcut {
        sequence: "Escape"
        enabled: IslandState.isInteractive && IslandState.mode !== "launcher" && IslandState.mode !== "mediaPlayer" && IslandState.mode !== "themePicker" && IslandState.mode !== "wallpaperPicker" && IslandState.mode !== "powerMenu"
        onActivated: IslandState.close()
    }

    // Full-area outside click catcher when interactive
    MouseArea {
        id: backdropCatcher
        anchors.fill: parent
        enabled: IslandState.isInteractive
        onClicked: mouse => {
            const p = mapToItem(islandContainer, mouse.x, mouse.y)
            if (p.x < 0 || p.y < 0 || p.x > islandContainer.width || p.y > islandContainer.height) {
                IslandState.close()
            }
        }
    }

    function handlePillWheel(event) {
        const action = Config.island.scrollAction || "volume"
        const dir = event.angleDelta.y > 0 ? 1 : -1
        if (IslandState.mode === "mediaPlayer" || IslandState.osdReturnMode === "mediaPlayer" || action === "volume") {
            AudioService.stepVolume(dir * 0.05)
            if (IslandState.mode === "idle" || IslandState.mode === "hover" || IslandState.mode === "mediaPlayer" || IslandState.mode === "osd") {
                IslandState.showOsd("volume", "", AudioService.volume, 1400)
            }
        } else if (action === "workspace") {
            HyprlandService.cycleWorkspace(-dir)
        }
    }

    // Invisible footprint tracker active ONLY during a transient OSD that interrupted Hover Bar or Media Player:
    // keeps return-to-previous-view accurate when OSD shrinks smaller, and cancels immediately if user hovers off.
    Item {
        id: osdHoverFootprint
        readonly property bool active: IslandState.mode === "osd" && IslandState.osdReturnMode !== ""
        readonly property int footprintW: IslandState.osdReturnMode === "mediaPlayer" ? mediaPlayerView.layoutWidth : hoverBarView.layoutWidth
        readonly property int footprintH: IslandState.osdReturnMode === "mediaPlayer" ? mediaPlayerView.layoutHeight : hoverBarView.layoutHeight
        anchors.horizontalCenter: parent.horizontalCenter
        y: islandContainer.y
        width: footprintW
        height: footprintH
        visible: active

        HoverHandler {
            enabled: osdHoverFootprint.active
            onHoveredChanged: {
                if (osdHoverFootprint.active && !hovered) {
                    IslandState.setHoverFootprintInside(false)
                }
            }
        }

        WheelHandler {
            enabled: osdHoverFootprint.active
            onWheel: event => window.handlePillWheel(event)
        }
    }

    // Hitbox region with subtle top/side cushion around the floating capsule
    Item {
        id: pillHitbox
        readonly property real activeW: osdHoverFootprint.active ? Math.max(islandContainer.width, osdHoverFootprint.footprintW) : islandContainer.width
        readonly property real activeH: osdHoverFootprint.active ? Math.max(islandContainer.height, osdHoverFootprint.footprintH) : islandContainer.height
        x: Math.round((window.width - activeW) / 2) - 8
        y: Math.max(0, islandContainer.y - Config.island.topMargin)
        width: activeW + 16
        height: activeH + Config.island.topMargin + 8
    }

    // Smooth GPU-accelerated Gaussian drop shadow tracking every morph frame
    RectangularShadow {
        id: islandShadow
        anchors.fill: islandContainer
        radius: islandContainer.radius
        blur: 20
        spread: -2
        offset: Qt.vector2d(0, 6)
        color: Theme.shadowColor
        opacity: Theme.isGlass ? 0.35 : 0.92

        Behavior on opacity {
            NumberAnimation { duration: Motion.fast; easing.type: Motion.curveOut }
        }
    }

    // Deterministic metrics for idle clock width so collapse animation never jitters
    TextMetrics {
        id: idleClockMetrics
        text: window.formattedTime
        font.family: Theme.displayFont
        font.pixelSize: Theme.fontSizeMd
        font.weight: Font.DemiBold
    }

    // Main morphing Dynamic Island capsule
    Rectangle {
        id: islandContainer

        readonly property int idleHeight: Math.max(34, Theme.fontSizeMd + 20)
        readonly property int idleWidth: Math.max(84, Math.ceil(idleClockMetrics.width) + idleDots.extraWidth + 36)

        readonly property int targetWidth: {
            switch (IslandState.mode) {
            case "hover": return hoverBarView.layoutWidth
            case "osd": return osdView.desiredWidth
            case "notification": return 416
            case "controlCenter": return 436
            case "mediaPlayer": return mediaPlayerView.layoutWidth
            case "launcher": return launcherView.layoutWidth
            case "themePicker": return themeSwitcherView.layoutWidth
            case "wallpaperPicker": return wallpaperPickerView.layoutWidth
            case "powerMenu": return powerMenuView.layoutWidth
            default: return idleWidth
            }
        }

        readonly property int targetHeight: {
            switch (IslandState.mode) {
            case "hover": return hoverBarView.layoutHeight
            case "osd": return osdView.desiredHeight
            case "notification": return notificationToastView.desiredHeight
            case "controlCenter": return Math.max(300, controlCenterView.targetContentHeight)
            case "mediaPlayer": return mediaPlayerView.layoutHeight
            case "launcher": return launcherView.desiredHeight
            case "themePicker": return themeSwitcherView.desiredHeight
            case "wallpaperPicker": return wallpaperPickerView.desiredHeight
            case "powerMenu": return powerMenuView.layoutHeight
            default: return idleHeight
            }
        }

        readonly property int targetRadius: {
            switch (IslandState.mode) {
            case "idle": return Math.min(Theme.radiusPill, Math.floor(targetHeight / 2))
            case "osd": return Math.min(Theme.radiusPill + 2, Math.floor(targetHeight / 2))
            case "notification": return Math.max(Theme.radiusMedium + 8, 24)
            case "hover": return Math.max(Theme.radiusPill, 26)
            default: return Math.max(Theme.radiusMedium + 10, 26)
            }
        }

        anchors.horizontalCenter: parent.horizontalCenter
        y: Math.max(0, Config.island.topMargin)

        width: targetWidth
        height: targetHeight
        radius: targetRadius
        color: Theme.bg
        border.width: Theme.borderWidth
        border.color: Theme.border
        clip: true

        Behavior on width {
            NumberAnimation { duration: Motion.morph; easing.type: Motion.curveExpo }
        }
        Behavior on height {
            NumberAnimation { duration: Motion.morph; easing.type: Motion.curveExpo }
        }
        Behavior on radius {
            NumberAnimation { duration: Motion.morph; easing.type: Motion.curveOut }
        }
        Behavior on color {
            ColorAnimation { duration: Motion.fast; easing.type: Motion.curveOut }
        }
        Behavior on border.color {
            ColorAnimation { duration: Motion.fast; easing.type: Motion.curveOut }
        }

        HoverHandler {
            id: islandHover
            onHoveredChanged: IslandState.setPointerInside(hovered)
        }

        // Pill scroll wheel action (volume or workspace cycling when in idle/hover/osd)
        WheelHandler {
            enabled: IslandState.mode === "idle" || IslandState.mode === "hover" || IslandState.mode === "osd" || IslandState.mode === "mediaPlayer"
            onWheel: event => window.handlePillWheel(event)
        }

        // Idle activity dots anchored cleanly in the top idle-pill slot (never floats mid-panel during collapse)
        IdlePillView {
            id: idleDots
            readonly property bool showInIdle: IslandState.mode === "idle"
            x: Math.round((islandContainer.width + Math.ceil(idleClockMetrics.width) - extraWidth) * 0.5 + 8)
            y: Math.round((islandContainer.idleHeight - height) * 0.5)
            mediaActive: MediaService.isPlaying
            hasUnreadNotifications: NotificationService.hasUnread
            opacity: showInIdle ? 1.0 : 0.0

            Behavior on opacity {
                SequentialAnimation {
                    PauseAnimation { duration: idleDots.showInIdle ? Motion.ms(115) : 0 }
                    NumberAnimation {
                        duration: idleDots.showInIdle ? Motion.ms(150) : Motion.ms(85)
                        easing.type: Easing.OutCubic
                    }
                }
            }
        }

        // Stage 1: Layout A Symmetrical Center-Clock Hover Bar (fixed target width centered inside clipped capsule)
        HoverBarView {
            id: hoverBarView
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: parent.top
            dateText: window.formattedDate
            capsuleRadius: Math.max(0, Math.round(islandContainer.radius) - Theme.borderWidth)
            onOpenControlCenter: IslandState.openMode("controlCenter")
            onOpenMediaPlayer: IslandState.openMode("mediaPlayer")
        }

        // Stage 2: Flat Borderless Control Center (fixed final width centered inside clipped capsule)
        ControlCenterView {
            id: controlCenterView
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: parent.top
            bootTimeText: window.bootTimeText
            onOpenSettingsRequested: window.openSettingsRequested()
        }

        // Expanded Audio-Reactive Media Player Card (fixed final width centered inside clipped capsule)
        MediaPlayerView {
            id: mediaPlayerView
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: parent.top
            capsuleRadius: Math.max(0, Math.round(islandContainer.radius) - Theme.borderWidth)
            onOpenAudioMixerRequested: {
                controlCenterView.audioMixerExpanded = true
                IslandState.openMode("controlCenter")
            }
        }

        // Shared-Element Gliding Clock (sits cleanly above Idle, Hover, and ControlCenter)
        SharedClock {
            id: sharedClock
            z: 10
            timeText: window.formattedTime
            containerWidth: islandContainer.width
            containerHeight: islandContainer.height
            idleHeight: islandContainer.idleHeight
            idleDotOffset: IslandState.mode === "idle" ? idleDots.extraWidth : 0
            onClicked: {
                if (IslandState.mode === "hover") {
                    IslandState.openMode("controlCenter")
                } else if (IslandState.mode === "controlCenter") {
                    IslandState.openMode("hover")
                }
            }
        }

        // Minimal Label-Free OSD Pill (stays pinned in the top pill zone when collapsing from tall cards)
        OsdView {
            id: osdView
            anchors.horizontalCenter: parent.horizontalCenter
            y: Math.round((Math.min(islandContainer.height, height) - height) * 0.5)
        }

        // In-Island Notification Toast (fixed final width centered inside clipped capsule)
        NotificationToastView {
            id: notificationToastView
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: parent.top
        }

        // Unified Morphing Launcher (Apps + Clipboard + Calculator)
        LauncherView {
            id: launcherView
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: parent.top
        }

        // Dynamite-style Vertical Theme Switcher (expanding banner + wallpaper fade)
        ThemeSwitcherView {
            id: themeSwitcherView
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: parent.top
        }

        // Switchable Horizontal Carousel & Grid Wallpaper Picker (cursor-slidable)
        WallpaperPickerView {
            id: wallpaperPickerView
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: parent.top
        }

        // Style A Power Menu Pill (5 elevated discs + inline confirmation morph)
        PowerMenuView {
            id: powerMenuView
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: parent.top
        }
    }
}
