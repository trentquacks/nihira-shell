import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Wayland
import Quickshell.Services.Pam
import "../core"
import "../services"
import "../island"
import "../components"

// Custom Native Quickshell Lock Screen (WlSessionLock + PAM):
// - Zero-stall startup: wallpaper pre-cached + GPU MultiEffect shadow (zero CPU Canvas shadowBlur freeze!)
// - Full-bleed edge-to-edge crisp wallpaper, cursor hidden, mouse interaction disabled
// - Large smooth-rounded SF Pro Rounded frosted-glass clock (~30% screen height, bold rounded edges, soft GPU shadow)
// - Symmetrical pop-out on lock & glide-in on unlock synced to WlSessionLock.secure
// - Clean Dynamic Island pill:
//   * Always keeps the lock icon visible (never swapped for a Caps icon!)
//   * Typing shows zero-blink fixed 20-dot pool
//   * Caps Lock toggle briefly shows "Caps On" / "Caps Off" beside the lock icon, then restores dots (or idle lock)
//   * Wrong password: neutral border always; gently expands pill + red lock icon, then deflates back
//   * Live media/DND/unread dots stay hidden while locked/typing and join smoothly on unlock
Scope {
    id: root

    property string passwordBuffer: ""
    property string _pendingPassword: ""
    property bool authenticating: false
    property bool authFailed: false
    property bool entering: false
    property bool unlocking: false
    property bool _enterStarted: false
    // 0.0 = giant centered frosted-glass clock | 1.0 = tucked inside the top Dynamic Island pill
    property real clockFly: 1.0

    // Brief inline Caps Lock text toggle inside the top lock pill (keeps lock icon visible!)
    property bool capsToastActive: false
    property bool capsToastOn: false

    SystemClock {
        id: lockClock
        precision: SystemClock.Minutes
    }

    readonly property string formattedTime: Qt.formatDateTime(
        lockClock.date,
        Config.island.clock24h ? "HH:mm" : "h:mm AP"
    )

    TextMetrics {
        id: idleClockMetrics
        text: root.formattedTime
        font.family: Theme.displayFont
        font.pixelSize: Theme.fontSizeMd
        font.weight: Font.DemiBold
    }

    readonly property int idlePillHeight: Math.max(34, Theme.fontSizeMd + 20)
    readonly property int compactLockPillWidth: Math.max(84, Math.ceil(idleClockMetrics.width) + 36)

    function kickEnterAnimation() {
        if (!LockState.locked || root._enterStarted || root.unlocking) return
        root._enterStarted = true
        enterFallbackTimer.stop()
        enterStartTimer.restart()
    }

    function handleKeyPress(event) {
        if (root.unlocking || root.authenticating) {
            event.accepted = true
            return
        }

        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            root.submitPassword()
            event.accepted = true
            return
        }

        if (event.key === Qt.Key_Escape) {
            root.passwordBuffer = ""
            root.authFailed = false
            root.capsToastActive = false
            event.accepted = true
            return
        }

        if (event.key === Qt.Key_Backspace) {
            if (event.modifiers & Qt.ControlModifier) {
                root.passwordBuffer = ""
            } else if (root.passwordBuffer.length > 0) {
                root.passwordBuffer = root.passwordBuffer.slice(0, -1)
            }
            root.authFailed = false
            root.capsToastActive = false
            event.accepted = true
            return
        }

        if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_U) {
            root.passwordBuffer = ""
            root.authFailed = false
            root.capsToastActive = false
            event.accepted = true
            return
        }

        if (event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier)) {
            return
        }
        const ch = event.text || ""
        if (ch.length > 0 && ch.charCodeAt(0) >= 32 && ch.charCodeAt(0) !== 127) {
            if (root.passwordBuffer.length < 128) {
                root.passwordBuffer += ch
                root.authFailed = false
                root.capsToastActive = false
            }
            event.accepted = true
        }
    }

    function submitPassword() {
        if (root.authenticating || root.unlocking) return
        if (root.passwordBuffer.length === 0) return

        root.authFailed = false
        root.capsToastActive = false
        root.authenticating = true
        root._pendingPassword = root.passwordBuffer
        root.passwordBuffer = ""
        pamWatchdog.restart()

        if (!pam.start()) {
            pamWatchdog.stop()
            root._pendingPassword = ""
            root.authenticating = false
            root.triggerFailure()
        }
    }

    function triggerFailure() {
        pamWatchdog.stop()
        root.capsToastActive = false
        root.authFailed = true
        failDeflateTimer.restart()
    }

    function beginUnlock() {
        enterStartTimer.stop()
        enterFallbackTimer.stop()
        lockEnterSequence.stop()
        pamWatchdog.stop()
        failDeflateTimer.stop()
        capsToastTimer.stop()
        root.entering = false
        root.authFailed = false
        root.capsToastActive = false
        root.unlocking = true
        LockState.unlocking = true
        unlockSequence.restart()
    }

    // Show brief "Caps On" / "Caps Off" text beside the lock icon (works both empty and mid-password!)
    Connections {
        target: SystemService
        function onCapsLockToggled(enabled) {
            if (!LockState.locked || root.unlocking || root.authenticating) return
            root.authFailed = false
            root.capsToastOn = enabled
            root.capsToastActive = true
            capsToastTimer.restart()
        }
    }

    Connections {
        target: LockState
        function onLockedChanged() {
            enterStartTimer.stop()
            enterFallbackTimer.stop()
            lockEnterSequence.stop()
            unlockSequence.stop()
            pamWatchdog.stop()
            failDeflateTimer.stop()
            capsToastTimer.stop()
            root.passwordBuffer = ""
            root._pendingPassword = ""
            root.authenticating = false
            root.authFailed = false
            root.capsToastActive = false
            root.unlocking = false

            if (LockState.locked) {
                root.clockFly = 1.0
                root.entering = true
                root._enterStarted = false
                enterFallbackTimer.restart()
            } else {
                LockState.unlocking = false
                root.entering = false
                root._enterStarted = false
                root.clockFly = 1.0
            }
        }
    }

    PamContext {
        id: pam
        config: "login"

        onPamMessage: {
            if (pam.responseRequired) {
                const pw = root._pendingPassword
                root._pendingPassword = ""
                pam.respond(pw)
            }
        }

        onCompleted: result => {
            pamWatchdog.stop()
            root._pendingPassword = ""
            root.authenticating = false
            if (result === PamResult.Success) {
                root.beginUnlock()
            } else {
                root.triggerFailure()
            }
        }

        onError: err => {
            console.warn("[nihira-shell] PAM lock error:", PamError.toString(err))
            pamWatchdog.stop()
            root._pendingPassword = ""
            root.authenticating = false
            root.triggerFailure()
        }
    }

    Timer {
        id: pamWatchdog
        interval: 8000
        repeat: false
        onTriggered: {
            if (root.authenticating) {
                pam.abort()
                root._pendingPassword = ""
                root.authenticating = false
                root.triggerFailure()
            }
        }
    }

    Timer {
        id: failDeflateTimer
        interval: 580
        repeat: false
        onTriggered: root.authFailed = false
    }

    Timer {
        id: capsToastTimer
        interval: 1050
        repeat: false
        onTriggered: root.capsToastActive = false
    }

    // Brief 1-2 frame beat after WlSessionLock.secure so Frame 1 shows clock inside pill before smooth pop-out
    Timer {
        id: enterStartTimer
        interval: 32
        repeat: false
        onTriggered: {
            if (LockState.locked && !root.unlocking) {
                lockEnterSequence.restart()
            }
        }
    }

    Timer {
        id: enterFallbackTimer
        interval: 140
        repeat: false
        onTriggered: root.kickEnterAnimation()
    }

    // Lock-in transition: clock pops smoothly OUT of the top Dynamic Island pill into center screen
    SequentialAnimation {
        id: lockEnterSequence

        NumberAnimation {
            target: root
            property: "clockFly"
            from: 1.0
            to: 0.0
            duration: Motion.ms(460)
            easing.type: Motion.curveExpo
        }

        ScriptAction {
            script: root.entering = false
        }
    }

    // Unlock transition: giant frosted-glass clock glides smoothly back INTO the top Dynamic Island pill
    SequentialAnimation {
        id: unlockSequence

        NumberAnimation {
            target: root
            property: "clockFly"
            to: 1.0
            duration: Motion.ms(380)
            easing.type: Motion.curveExpo
        }

        PauseAnimation { duration: 40 }

        ScriptAction {
            script: LockState.unlockNow()
        }
    }

    WlSessionLock {
        id: sessionLock
        locked: LockState.locked

        onSecureChanged: {
            if (secure && LockState.locked) {
                root.kickEnterAnimation()
            }
        }

        WlSessionLockSurface {
            id: lockSurface
            color: "#07080d"

            Item {
                id: surfaceRoot
                anchors.fill: parent
                focus: true

                readonly property int bigClockPx: Math.max(200, Math.min(380, Math.round(height * 0.30)))
                readonly property int desktopIdlePillWidth: Math.max(84, Math.ceil(idleClockMetrics.width) + lockIdleDots.extraWidth + 36)

                function refreshFrost() {
                    if (width > 100 && height > 100 && clockBox.width > 100 && clockBox.height > 80) {
                        LockState.requestFrostedPatch(width, height, clockBox.width, clockBox.height)
                    }
                }

                Component.onCompleted: {
                    forceActiveFocus()
                    refreshFrost()
                    if (sessionLock.secure && LockState.locked) {
                        root.kickEnterAnimation()
                    }
                }
                onWidthChanged: refreshFrost()
                onHeightChanged: refreshFrost()

                Connections {
                    target: LockState
                    function onLockedChanged() {
                        if (LockState.locked) {
                            surfaceRoot.forceActiveFocus()
                            surfaceRoot.refreshFrost()
                        }
                    }
                    function onWallpaperUrlChanged() {
                        surfaceRoot.refreshFrost()
                    }
                }

                Keys.onPressed: event => root.handleKeyPress(event)

                // Hide cursor completely & ignore all mouse clicks during lock
                MouseArea {
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.BlankCursor
                    acceptedButtons: Qt.NoButton
                    z: 100
                }

                // 1. Full-bleed edge-to-edge crisp wallpaper (hits QPixmapCache on Frame 1 = zero flash, zero stall!)
                Rectangle {
                    anchors.fill: parent
                    color: Theme.rawBgSolid
                }

                Image {
                    id: lockBg
                    anchors.fill: parent
                    source: LockState.wallpaperUrl
                    fillMode: Image.PreserveAspectCrop
                    clip: true
                    smooth: true
                    mipmap: true
                    asynchronous: false
                    cache: true
                    visible: status === Image.Ready
                }

                TextMetrics {
                    id: bigClockMetrics
                    text: root.formattedTime
                    font.family: Theme.displayFont
                    font.pixelSize: surfaceRoot.bigClockPx
                    font.weight: Font.Black
                }

                // 2. Centered Smooth-Rounded Frosted-Glass Clock (zero CPU blur stall, pure GPU soft shadow!)
                Item {
                    id: clockBox

                    readonly property int boxW: Math.min(surfaceRoot.width, Math.max(420, Math.ceil(bigClockMetrics.width) + 180))
                    readonly property int boxH: Math.min(surfaceRoot.height, Math.max(260, Math.ceil(bigClockMetrics.height) + 150))

                    readonly property real p: root.clockFly
                    readonly property real targetScale: Theme.fontSizeMd / Math.max(1, surfaceRoot.bigClockPx)
                    readonly property real curScale: 1.0 + (targetScale - 1.0) * p

                    readonly property real pillCenterY: Math.max(0, Config.island.topMargin) + root.idlePillHeight * 0.5
                    readonly property real targetOffsetX: -lockIdleDots.extraWidth * 0.5
                    readonly property real curOffsetX: targetOffsetX * p
                    readonly property real curOffsetY: (pillCenterY - surfaceRoot.height * 0.5) * p

                    width: boxW
                    height: boxH
                    x: Math.round((surfaceRoot.width - width) * 0.5)
                    y: Math.round((surfaceRoot.height - height) * 0.5)

                    onWidthChanged: surfaceRoot.refreshFrost()
                    onHeightChanged: surfaceRoot.refreshFrost()

                    transform: [
                        Scale {
                            origin.x: clockBox.width * 0.5
                            origin.y: clockBox.height * 0.5
                            xScale: clockBox.curScale
                            yScale: clockBox.curScale
                        },
                        Translate {
                            x: clockBox.curOffsetX
                            y: clockBox.curOffsetY
                        }
                    ]

                    // 2A. Exact-aligned even ambient shadow sourced directly from clockCanvas (0.0px offset!)
                    MultiEffect {
                        anchors.fill: parent
                        z: 1
                        source: clockCanvas
                        autoPaddingEnabled: false
                        blurEnabled: true
                        blur: 0.80
                        blurMax: 44
                        colorization: 1.0
                        colorizationColor: "#000000"
                        opacity: 0.22 * Math.max(0.0, 1.0 - clockBox.p * 2.2)
                        visible: opacity > 0.01
                    }

                    // 2B. Fast 2ms Frosted-Glass Vector Digits (SF Pro Rounded Black, pure clean alpha edges!)
                    Canvas {
                        id: clockCanvas
                        anchors.fill: parent
                        z: 2
                        smooth: true
                        layer.enabled: true
                        layer.smooth: true
                        opacity: Math.max(0.0, 1.0 - clockBox.p * 1.45)
                        visible: opacity > 0.01

                        property string activeFrostUrl: ""
                        property bool _paintScheduled: false

                        function schedulePaint() {
                            if (_paintScheduled) return
                            _paintScheduled = true
                            Qt.callLater(function() {
                                clockCanvas._paintScheduled = false
                                clockCanvas.requestPaint()
                            })
                        }

                        function syncAndPaint() {
                            const url = LockState.frostedPatchUrl
                            if (url && url !== activeFrostUrl) {
                                if (activeFrostUrl) unloadImage(activeFrostUrl)
                                activeFrostUrl = url
                                loadImage(url)
                            }
                            schedulePaint()
                        }

                        Component.onCompleted: syncAndPaint()
                        onWidthChanged: schedulePaint()
                        onHeightChanged: schedulePaint()
                        onImageLoaded: schedulePaint()

                        Connections {
                            target: LockState
                            function onFrostedPatchUrlChanged() {
                                clockCanvas.syncAndPaint()
                            }
                        }

                        Connections {
                            target: root
                            function onFormattedTimeChanged() {
                                clockCanvas.schedulePaint()
                            }
                        }

                        onPaint: {
                            const ctx = getContext("2d")
                            const w = width
                            const h = height
                            if (w <= 4 || h <= 4) return

                            ctx.clearRect(0, 0, w, h)
                            ctx.save()

                            const px = surfaceRoot.bigClockPx
                            ctx.font = "900 " + px + "px \"" + Theme.displayFont + "\""
                            ctx.textAlign = "center"
                            ctx.textBaseline = "middle"

                            // Pure clean SF Pro Rounded Black vector mask (no dark destination-over edge fringe!)
                            ctx.fillStyle = "#ffffff"
                            ctx.fillText(root.formattedTime, w * 0.5, h * 0.51)

                            ctx.globalCompositeOperation = "source-in"
                            if (clockCanvas.activeFrostUrl && isImageLoaded(clockCanvas.activeFrostUrl)) {
                                ctx.drawImage(clockCanvas.activeFrostUrl, 0, 0, w, h)
                            } else {
                                const fg = ctx.createLinearGradient(0, h * 0.15, 0, h * 0.85)
                                fg.addColorStop(0.0, "rgba(246, 249, 255, 0.90)")
                                fg.addColorStop(1.0, "rgba(216, 228, 248, 0.78)")
                                ctx.fillStyle = fg
                                ctx.fillRect(0, 0, w, h)
                            }

                            ctx.restore()
                        }
                    }

                    // 2C. Crisp solid white digits crossfading seamlessly during flight (both lock-in & unlock!)
                    Text {
                        anchors.centerIn: parent
                        z: 3
                        text: root.formattedTime
                        color: Theme.fg
                        renderType: Text.CurveRendering
                        font.family: Theme.displayFont
                        font.pixelSize: surfaceRoot.bigClockPx
                        font.weight: Font.Black
                        opacity: {
                            const p = clockBox.p
                            if (p <= 0.02) return 0.0
                            if (p < 0.72) return Math.min(1.0, p * 1.7)
                            return Math.max(0.0, 1.0 - (p - 0.72) / 0.22)
                        }
                        visible: opacity > 0.01
                    }
                }

                // 3. Top Dynamic Island Pill (persistent lock icon, brief Caps On/Off text, zero-blink dots!)
                RectangularShadow {
                    anchors.fill: topLockPill
                    radius: topLockPill.radius
                    blur: 20
                    spread: -2
                    offset: Qt.vector2d(0, 6)
                    color: Theme.shadowColor
                    opacity: Theme.isGlass ? 0.35 : 0.92
                }

                Rectangle {
                    id: topLockPill

                    readonly property bool hasText: root.passwordBuffer.length > 0
                    readonly property int shownDots: Math.min(root.passwordBuffer.length, 20)
                    readonly property bool showDesktopHandOff: root.unlocking || (root.entering && root.clockFly > 0.55)
                    readonly property bool showCapsToast: root.capsToastActive && !root.authenticating && !root.unlocking && !root.authFailed && !showDesktopHandOff
                    readonly property bool showLeftAnchoredLock: hasText || showCapsToast

                    readonly property int targetWidth: {
                        if (showDesktopHandOff) return surfaceRoot.desktopIdlePillWidth
                        if (root.authFailed) return root.compactLockPillWidth + 32
                        if (showCapsToast) return Math.max(122, 40 + capsLabel.implicitWidth + 20)
                        if (root.authenticating) return root.compactLockPillWidth + 20
                        if (hasText) return Math.max(124, Math.min(286, 40 + shownDots * 11 + 20))
                        return root.compactLockPillWidth
                    }

                    readonly property int targetHeight: {
                        if (root.authFailed) return root.idlePillHeight + 4
                        return root.idlePillHeight
                    }

                    anchors.horizontalCenter: parent.horizontalCenter
                    y: Math.max(0, Config.island.topMargin)

                    width: targetWidth
                    height: targetHeight
                    radius: Math.min(Theme.radiusPill, Math.floor(height / 2))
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

                    onWidthChanged: {
                        if (showLeftAnchoredLock) {
                            lockGlyph.latchedLeftOffset = -width * 0.5 + 18
                        }
                    }
                    onShowLeftAnchoredLockChanged: {
                        if (showLeftAnchoredLock) {
                            lockGlyph.latchedLeftOffset = -width * 0.5 + 18
                        }
                    }

                    // A. Persistent Lock Icon (pixel-locked center on puff/deflate, zero post-PAM flash on unlock!)
                    NihiraIcon {
                        id: lockGlyph
                        readonly property real morphIn: Math.max(0.0, Math.min(1.0, (0.72 - root.clockFly) / 0.58))
                        property real latchedLeftOffset: -topLockPill.width * 0.5 + 18
                        property real leftBlend: topLockPill.showLeftAnchoredLock ? 1.0 : 0.0
                        property real stateScale: root.authFailed ? 1.14 : (topLockPill.showLeftAnchoredLock ? 0.86 : 1.0)
                        property real authHideBlend: (root.authenticating || root.unlocking) ? 1.0 : 0.0

                        Behavior on leftBlend {
                            NumberAnimation { duration: Motion.morph; easing.type: Motion.curveExpo }
                        }
                        Behavior on stateScale {
                            NumberAnimation { duration: Motion.fast; easing.type: Motion.curveOut }
                        }
                        Behavior on authHideBlend {
                            NumberAnimation { duration: Motion.fast; easing.type: Motion.curveOut }
                        }

                        name: "lock"
                        size: 16
                        color: root.authFailed ? Theme.red : (topLockPill.showLeftAnchoredLock ? Theme.fgMuted : Theme.fg)
                        scale: stateScale * (0.55 + 0.45 * morphIn)
                        anchors.verticalCenter: parent.verticalCenter

                        readonly property real centerOffset: -implicitWidth * 0.5
                        x: topLockPill.width * 0.5 + centerOffset + (latchedLeftOffset - centerOffset) * leftBlend
                        opacity: morphIn * (1.0 - authHideBlend)
                        visible: opacity > 0.01

                        Behavior on color {
                            ColorAnimation { duration: Motion.fast }
                        }
                    }

                    // B. Fixed 20-dot pool (smoothly yields briefly during Caps On/Off toast, then restores without blinking!)
                    Item {
                        id: dotsContainer
                        anchors.verticalCenter: parent.verticalCenter
                        x: 38
                        width: 220
                        height: 8
                        opacity: (topLockPill.hasText && !topLockPill.showCapsToast && !root.authenticating && !root.unlocking) ? 1.0 : 0.0
                        visible: opacity > 0.01

                        Behavior on opacity {
                            NumberAnimation { duration: Motion.fast; easing.type: Motion.curveOut }
                        }

                        Repeater {
                            model: 20

                            delegate: Rectangle {
                                id: pwDot
                                required property int index
                                readonly property bool dotActive: index < topLockPill.shownDots

                                x: index * 11
                                anchors.verticalCenter: parent.verticalCenter
                                width: 6
                                height: 6
                                radius: 3
                                color: Theme.fg
                                opacity: dotActive ? 1.0 : 0.0
                                scale: dotActive ? 1.0 : 0.25
                                visible: opacity > 0.01

                                Behavior on opacity {
                                    NumberAnimation { duration: Motion.fast; easing.type: Motion.curveOut }
                                }
                                Behavior on scale {
                                    NumberAnimation { duration: Motion.medium; easing.type: Motion.curveExpo }
                                }
                            }
                        }
                    }

                    // C. Brief "Caps On" / "Caps Off" text beside persistent lock icon (no extra Caps icon!)
                    Text {
                        id: capsLabel
                        anchors.verticalCenter: parent.verticalCenter
                        x: 38
                        text: root.capsToastOn ? "Caps On" : "Caps Off"
                        color: root.capsToastOn ? Theme.fg : Theme.fgMuted
                        font.family: Theme.bodyFont
                        font.pixelSize: Theme.fontSizeSm
                        font.weight: Font.DemiBold
                        opacity: topLockPill.showCapsToast ? 1.0 : 0.0
                        visible: opacity > 0.01

                        Behavior on opacity {
                            NumberAnimation { duration: Motion.fast; easing.type: Motion.curveOut }
                        }
                    }

                    // D. Verifying PAM state: quiet neutral dots
                    Row {
                        anchors.centerIn: parent
                        spacing: 6
                        opacity: (root.authenticating && !root.unlocking) ? 1.0 : 0.0
                        visible: opacity > 0.01

                        Behavior on opacity {
                            NumberAnimation { duration: Motion.fast }
                        }

                        Repeater {
                            model: 3

                            delegate: Rectangle {
                                id: verifyDot
                                required property int index
                                width: 5
                                height: 5
                                radius: 2.5
                                color: Theme.fgMuted

                                SequentialAnimation on opacity {
                                    running: root.authenticating && !root.unlocking
                                    loops: Animation.Infinite
                                    PauseAnimation { duration: verifyDot.index * 120 }
                                    NumberAnimation { from: 0.28; to: 0.95; duration: 280; easing.type: Easing.InOutSine }
                                    NumberAnimation { from: 0.95; to: 0.28; duration: 280; easing.type: Easing.InOutSine }
                                    PauseAnimation { duration: (2 - verifyDot.index) * 120 }
                                }
                            }
                        }
                    }

                    // E. Native crisp clock inside top pill (continuously crossfades with lock icon during lock-in & unlock!)
                    Text {
                        id: landingClock
                        readonly property real morphOut: Math.max(0.0, Math.min(1.0, (root.clockFly - 0.48) / 0.44))
                        text: root.formattedTime
                        color: Theme.fg
                        font.family: Theme.displayFont
                        font.pixelSize: Theme.fontSizeMd
                        font.weight: Font.DemiBold
                        font.letterSpacing: -0.2
                        scale: 0.78 + 0.22 * morphOut
                        anchors.verticalCenter: parent.verticalCenter
                        x: Math.round((topLockPill.width - implicitWidth - lockIdleDots.extraWidth) * 0.5)
                        opacity: morphOut
                        visible: opacity > 0.01
                    }

                    // F. Live Idle Status Dots (STRICTLY hidden while locked/typing — joins seamlessly on unlock!)
                    IdlePillView {
                        id: lockIdleDots
                        mediaActive: MediaService.isPlaying
                        hasUnreadNotifications: NotificationService.hasUnread
                        anchors.verticalCenter: parent.verticalCenter
                        x: landingClock.x + landingClock.width + 8
                        opacity: root.clockFly > 0.68
                            ? Math.min(1.0, (root.clockFly - 0.68) / 0.26)
                            : 0.0
                    }
                }
            }
        }
    }
}
