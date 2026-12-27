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
    required property string formattedTime
    required property string formattedDate
    required property string bootTimeText
    signal openSettingsRequested()

    screen: targetScreen

    anchors {
        top: true
        left: true
        right: true
    }

    // Full-monitor transparent canvas (without bottom anchor so top exclusiveZone stays intact!)
    // so backdropCatcher catches outside clicks all the way to the bottom/side screen edges.
    implicitHeight: targetScreen ? targetScreen.height : 1080
    color: "transparent"

    // Optional exclusive zone so tiled windows sit cleanly below the idle pill with a breathing gap.
    // Automatically bypassed while Auto-Hide is active so windows reclaim full height without reflowing on hover.
    // Automatically subtracts Hyprland's general:gaps_out so reserveGap=0px sits truly 0px below the pill.
    readonly property bool effectiveReserveSpace: Config.island.reserveSpace && !Config.island.autoHide
    exclusionMode: effectiveReserveSpace ? ExclusionMode.Normal : ExclusionMode.Ignore
    exclusiveZone: effectiveReserveSpace
        ? Math.max(0, islandContainer.idleHeight + Math.max(0, Config.island.topMargin) + Config.island.reserveGap - HyprlandService.gapsOutTop)
        : 0

    // Unified fullscreen & OLED auto-hide lifecycle choreography:
    // - Always stays on Overlay so Hyprland's fadeLayersIn/fadeLayersOut never washes out our animations.
    // - On normal desktop (autoHide off): scale 1.0, visible & hoverable.
    // - Entering fullscreen or idle with autoHide on: contracts cleanly in place to 0x0 (zero lit OLED pixels).
    // - Fullscreen uses a 0x0 click-through mask (emptyHitbox); desktop auto-hide uses a razor-thin
    //   top-center edge strip (autoHideEdgeHitbox) to summon Hover Bar without blocking browser tabs.
    // - Using shell while hidden (Hover Bar on desktop / panel / OSD / notification): inflates cleanly in place
    //   from 0 -> target; on close/finish, morphs back into the Idle Clock Pill first, holds a crisp beat
    //   (+ optional desktop autoHideDelayMs), then shrinks cleanly to nothing!
    readonly property bool monitorFullscreen: targetScreen ? HyprlandService.isMonitorFullscreen(targetScreen.name) : false
    readonly property bool autoHideEnabled: !!Config.island.autoHide
    readonly property bool autoHideActive: autoHideEnabled && !monitorFullscreen
    readonly property bool shouldAutoDeflate: monitorFullscreen || autoHideEnabled
    readonly property bool sessionUnlocking: LockState.unlocking
    readonly property bool modeNeedsVisible:
        sessionUnlocking ||
        IslandState.isInteractive ||
        IslandState.mode === "osd" ||
        IslandState.mode === "notification" ||
        (autoHideActive && IslandState.mode === "hover")
    property bool _useDeflateCurve: shouldAutoDeflate && !modeNeedsVisible
    property bool islandDeflated: shouldAutoDeflate && !modeNeedsVisible
    property bool _hadActiveShellMode: false

    function _setDeflated(next) {
        _useDeflateCurve = next
        islandDeflated = next
    }

    readonly property bool windowPointerInside: window.visible && (
        islandHover.hovered ||
        (window.autoHideActive && (edgeHover.hovered || topBridgeHover.hovered))
    )

    onWindowPointerInsideChanged: IslandState.setPointerInside(windowPointerInside)

    function _isInteractiveMode(m) {
        return m === "controlCenter" ||
            m === "mediaPlayer" ||
            m === "launcher" ||
            m === "clipboard" ||
            m === "themePicker" ||
            m === "wallpaperPicker" ||
            m === "powerMenu"
    }

    function _syncDeflateState() {
        // Compute directly from leaf properties rather than intermediate derived bindings
        // (Qt6 evaluates onXChanged handlers before dependent bindings re-evaluate).
        const fs = monitorFullscreen
        const ah = autoHideEnabled
        const ahActive = ah && !fs
        const shouldDeflate = fs || ah
        const unlocking = sessionUnlocking
        const m = IslandState.mode
        const needsVisible =
            unlocking ||
            _isInteractiveMode(m) ||
            m === "osd" ||
            m === "notification" ||
            (ahActive && m === "hover")

        if (needsVisible || m === "hover") {
            _hadActiveShellMode = true
        }

        if (!shouldDeflate) {
            deflatePauseTimer.stop()
            _setDeflated(false)
            if (m === "idle") {
                _hadActiveShellMode = false
            }
            return
        }

        if (needsVisible) {
            deflatePauseTimer.stop()
            _setDeflated(false)
            return
        }

        // Fullscreen active: hover bar must never stay open on the focused/hovered fullscreen monitor
        const wasHover = (m === "hover")
        if (wasHover && fs && (!targetScreen || HyprlandService.focusedMonitorName === targetScreen.name || windowPointerInside)) {
            IslandState.close()
            return
        }

        // On desktop auto-hide, never deflate out from under an actively pending hover reveal
        if (ahActive && IslandState.expandPending) {
            deflatePauseTimer.stop()
            return
        }

        if (!islandDeflated) {
            const needMorphToClock = _hadActiveShellMode || wasHover
            const extraDelay = ahActive
                ? Math.max(0, Math.min(5000, Config.island.autoHideDelayMs || 0))
                : 0
            if (needMorphToClock && (Motion.enabled || extraDelay > 0)) {
                // Phase 1: morph cleanly back into the Idle Clock Pill (+ optional delay) before shrinking to nothing
                const morphBeat = Motion.enabled ? Motion.ms(310) : 0
                deflatePauseTimer.interval = Math.max(16, morphBeat + extraDelay)
                deflatePauseTimer.restart()
            } else {
                // Already idle when entering fullscreen or toggling auto-hide -> shrink smoothly in place right away
                deflatePauseTimer.stop()
                _hadActiveShellMode = false
                _setDeflated(true)
            }
        }
    }

    onMonitorFullscreenChanged: _syncDeflateState()
    onAutoHideEnabledChanged: _syncDeflateState()
    onSessionUnlockingChanged: _syncDeflateState()

    Connections {
        target: IslandState
        function onModeChanged() {
            if (IslandState.mode === "hover") {
                window._hadActiveShellMode = true
                if (window.monitorFullscreen && (!window.targetScreen || HyprlandService.focusedMonitorName === window.targetScreen.name)) {
                    IslandState.close()
                    return
                }
            } else if (!window.monitorFullscreen && !window.autoHideEnabled && IslandState.mode === "idle") {
                window._hadActiveShellMode = false
            }
            window._syncDeflateState()
        }
        function onExpandPendingChanged() {
            if (window.autoHideEnabled && !window.monitorFullscreen) {
                window._syncDeflateState()
            }
        }
    }

    Timer {
        id: deflatePauseTimer
        interval: 310
        repeat: false
        onTriggered: {
            const fs = window.monitorFullscreen
            const ah = window.autoHideEnabled
            const ahActive = ah && !fs
            const m = IslandState.mode
            const needsVisible =
                window.sessionUnlocking ||
                window._isInteractiveMode(m) ||
                m === "osd" ||
                m === "notification" ||
                (ahActive && m === "hover")
            if ((fs || ah) && !needsVisible && !(ahActive && IslandState.expandPending)) {
                window._hadActiveShellMode = false
                window._setDeflated(true)
            }
        }
    }

    WlrLayershell.namespace: "nihira-shell-island"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: IslandState.isInteractive
        ? WlrKeyboardFocus.Exclusive
        : WlrKeyboardFocus.None

    // Empty 0x0 region used while fullscreen (non-interactive) so all pointer/scroll events pass straight through
    Item {
        id: emptyHitbox
        width: 0
        height: 0
    }

    readonly property bool bridgeEligible: window.visible && window.autoHideActive && (!IslandState.isInteractive || IslandState.mode === "mediaPlayer")

    // Razor-thin top-center trigger strip used while desktop auto-hide is deflated (0x0):
    // keeps left browser tabs and right window controls 100% click-through.
    Item {
        id: autoHideEdgeHitbox
        anchors.horizontalCenter: parent.horizontalCenter
        y: 0
        width: Math.max(islandContainer.idleWidth + 80, 200)
        height: 5

        HoverHandler {
            id: edgeHover
            enabled: window.bridgeEligible
        }
    }

    // Seamless hover bridge across the topMargin gap (y = 0 .. islandContainer.y) while revealed
    // in desktop auto-hide mode so parking at y = 0 or sliding down into the bar never flickers.
    Item {
        id: topBridgeArea
        visible: window.bridgeEligible && !window.islandDeflated
        anchors.horizontalCenter: parent.horizontalCenter
        y: 0
        width: Math.max(autoHideEdgeHitbox.width, islandContainer.width)
        height: Math.max(autoHideEdgeHitbox.height, Math.max(0, islandContainer.y) + 6)

        HoverHandler {
            id: topBridgeHover
            enabled: topBridgeArea.visible
        }
    }

    // Click-through everywhere except the floating island, top-center edge trigger (auto-hide), or interactive backdrop
    mask: Region {
        item: IslandState.isInteractive
            ? backdropCatcher
            : (window.monitorFullscreen
                ? emptyHitbox
                : (window.autoHideActive && window.islandDeflated
                    ? autoHideEdgeHitbox
                    : pillHitbox))
    }

    // Background pre-cache of active wallpaper in Qt's scenegraph so LockScreen renders Frame 1 with 0ms stall
    Image {
        width: 1
        height: 1
        opacity: 0.0
        visible: window.visible
        asynchronous: true
        cache: true
        source: window.visible ? LockState.wallpaperUrl : ""
    }

    // Dismiss on Escape when interactive (views with key handlers handle Escape directly)
    Shortcut {
        sequence: "Escape"
        enabled: window.visible && IslandState.isInteractive && IslandState.mode !== "controlCenter" && IslandState.mode !== "launcher" && IslandState.mode !== "clipboard" && IslandState.mode !== "mediaPlayer" && IslandState.mode !== "themePicker" && IslandState.mode !== "wallpaperPicker" && IslandState.mode !== "powerMenu"
        onActivated: IslandState.close()
    }

    // Full-screen outside click catcher when interactive (dismisses immediately on any click outside capsule)
    MouseArea {
        id: backdropCatcher
        anchors.fill: parent
        enabled: IslandState.isInteractive
        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
        onPressed: mouse => {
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
                IslandState.setHoverFootprintInside(osdHoverFootprint.active && hovered)
            }
        }

        WheelHandler {
            enabled: osdHoverFootprint.active
            onWheel: event => window.handlePillWheel(event)
        }
    }

    // Hitbox region with subtle top/side cushion around the floating capsule.
    // Anchored at y = 0 and at least autoHideEdgeHitbox.width wide during auto-hide reveals so
    // switching mask from autoHideEdgeHitbox -> pillHitbox on Frame 0 never drops pointer hover.
    Item {
        id: pillHitbox
        readonly property real minAutoHideW: window.autoHideActive ? autoHideEdgeHitbox.width : 0
        readonly property real activeW: Math.max(
            minAutoHideW,
            osdHoverFootprint.active ? Math.max(islandContainer.width, osdHoverFootprint.footprintW) : islandContainer.width
        )
        readonly property real activeH: osdHoverFootprint.active ? Math.max(islandContainer.height, osdHoverFootprint.footprintH) : islandContainer.height
        x: Math.round((window.width - activeW) / 2) - 8
        y: 0
        width: activeW + 16
        height: Math.max(
            window.autoHideActive ? autoHideEdgeHitbox.height : 0,
            Math.max(0, islandContainer.y + activeH + 8)
        )
    }

    // Native capsule contraction/expansion wrapper: stays 100% opaque while the capsule morphs
    // width/height/radius, tapering cleanly to 0 only over the final 10px so border & shadow vanish cleanly.
    // Stays visible (at opacity 0.0 until width > 0) as soon as deflation ends or an interactive panel opens
    // so Frame-0 forceActiveFocus() on PowerMenu / Launcher / Clipboard / ControlCenter is never dropped by Qt.
    Item {
        id: islandStage
        anchors.fill: parent
        readonly property real edgeFade: Math.min(1.0, Math.min(islandContainer.width, islandContainer.height) / 10.0)
        opacity: edgeFade
        visible: !window.islandDeflated || IslandState.isInteractive || (islandContainer.width > 0.5 && islandContainer.height > 0.5)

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
            if (window.islandDeflated) return 0
            switch (IslandState.mode) {
            case "hover": return hoverBarView.layoutWidth
            case "osd": return osdView.desiredWidth
            case "notification": return 416
            case "controlCenter": return 436
            case "mediaPlayer": return mediaPlayerView.layoutWidth
            case "launcher": return appLauncherView.layoutWidth
            case "clipboard": return clipboardView.layoutWidth
            case "themePicker": return themeSwitcherView.layoutWidth
            case "wallpaperPicker": return wallpaperPickerView.layoutWidth
            case "powerMenu": return powerMenuView.layoutWidth
            default: return idleWidth
            }
        }

        readonly property int targetHeight: {
            if (window.islandDeflated) return 0
            switch (IslandState.mode) {
            case "hover": return hoverBarView.layoutHeight
            case "osd": return osdView.desiredHeight
            case "notification": return notificationToastView.desiredHeight
            case "controlCenter": return Math.max(220, controlCenterView.targetContentHeight)
            case "mediaPlayer": return mediaPlayerView.layoutHeight
            case "launcher": return appLauncherView.desiredHeight
            case "clipboard": return clipboardView.desiredHeight
            case "themePicker": return themeSwitcherView.desiredHeight
            case "wallpaperPicker": return wallpaperPickerView.desiredHeight
            case "powerMenu": return powerMenuView.layoutHeight
            default: return idleHeight
            }
        }

        readonly property int targetRadius: {
            if (window.islandDeflated) return Math.min(Theme.radiusPill, Math.floor(idleHeight / 2))
            switch (IslandState.mode) {
            case "idle": return Math.min(Theme.radiusPill, Math.floor(targetHeight / 2))
            case "osd": return Math.min(Theme.radiusPill + 2, Math.floor(targetHeight / 2))
            case "notification": return Math.max(Theme.radiusMedium + 8, 24)
            case "hover": return Math.max(Theme.radiusPill, 26)
            default: return Math.max(Theme.radiusMedium + 10, 26)
            }
        }

        anchors.horizontalCenter: parent.horizontalCenter
        // Keep capsule centered on the idle pill's vertical midpoint whenever contracting below idleHeight
        y: Math.max(0, Config.island.topMargin) + Math.max(0, idleHeight - height) * 0.5 + notificationToastView.capsuleOffsetY

        width: targetWidth
        height: targetHeight
        radius: targetRadius
        color: Theme.bg
        border.width: Theme.borderWidth
        border.color: Theme.border
        clip: true

        Behavior on width {
            NumberAnimation {
                duration: window._useDeflateCurve ? Motion.ms(250) : Motion.morph
                easing.type: window._useDeflateCurve ? Easing.InOutQuad : Motion.curveExpo
            }
        }
        Behavior on height {
            NumberAnimation {
                duration: window._useDeflateCurve ? Motion.ms(250) : Motion.morph
                easing.type: window._useDeflateCurve ? Easing.InOutQuad : Motion.curveExpo
            }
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
        }

        // Pill scroll wheel action (volume or workspace cycling when in idle/hover/osd)
        WheelHandler {
            enabled: IslandState.mode === "idle" || IslandState.mode === "hover" || IslandState.mode === "osd" || IslandState.mode === "mediaPlayer"
            onWheel: event => window.handlePillWheel(event)
        }

        // Idle activity dots locked in opacity & position with SharedClock (never flash on Control Center subpages)
        IdlePillView {
            id: idleDots
            readonly property bool keepBesideClock: IslandState.mode === "idle" || (IslandState.mode !== "controlCenter" && IslandState.mode !== "hover" && !sharedClock.shown && sharedClock.ccBlend < 0.05)
            property real idleOnlyFade: keepBesideClock ? 1.0 : 0.0

            Behavior on idleOnlyFade {
                NumberAnimation { duration: Motion.ms(60); easing.type: Motion.curveOut }
            }

            x: Math.round(sharedClock.x + sharedClock.width + 8 * sharedClock.deflateScale)
            y: Math.round(sharedClock.y + (sharedClock.height - height) * 0.5)
            transformOrigin: Item.Left
            scale: sharedClock.deflateScale
            mediaActive: MediaService.isPlaying
            hasUnreadNotifications: NotificationService.hasUnread
            opacity: idleOnlyFade * sharedClock.opacity * Math.max(0.0, 1.0 - sharedClock.ccBlend * 2.2)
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
                controlCenterView.openSubpage("audio")
                IslandState.openMode("controlCenter")
            }
        }

        // Shared-Element Gliding Clock (sits cleanly above Idle, Hover, and ControlCenter main page)
        SharedClock {
            id: sharedClock
            z: 10
            timeText: window.formattedTime
            containerWidth: islandContainer.width
            containerHeight: islandContainer.height
            idleHeight: islandContainer.idleHeight
            idleDotOffset: idleDots.keepBesideClock ? idleDots.extraWidth : 0
            hiddenBySubpage: IslandState.mode === "controlCenter" && controlCenterView.activePage !== "main"
            hiddenByDeflation: window.islandDeflated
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

        // Apps A — Minimal Speed List App Launcher (440px)
        AppLauncherView {
            id: appLauncherView
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: parent.top
        }

        // Direction A — Split-Preview Clipboard History (580px)
        ClipboardView {
            id: clipboardView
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
}
