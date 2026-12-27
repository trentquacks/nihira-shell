import QtQuick
import "../core"

// Shared-element clock that physically glides between IdlePill, HoverBar, and ControlCenter:
// - Screen-center-invariant horizontal path (zero quadratic boomerang on ControlCenter <-> Idle)
// - Single monotonic vertical center driver (zero downward arch or tail-end snap)
// - Continuous float GPU glyph scale (144fps sub-pixel morph, zero integer pixelSize stepping)
// - Synchronized subpage slide/fade with ControlCenterMainPage (never teleports to center on drill-in)
Item {
    id: root

    required property string timeText
    required property real containerWidth
    required property real containerHeight
    property int idleHeight: Math.max(34, Theme.fontSizeMd + 20)
    property int hoverHeight: 82
    property int controlCenterWidth: 436
    property int idleDotOffset: 0
    property bool hiddenBySubpage: false
    property bool hiddenByDeflation: false

    signal clicked()

    readonly property bool shown:
        !hiddenByDeflation && (
            IslandState.mode === "idle" ||
            IslandState.mode === "hover" ||
            (IslandState.mode === "controlCenter" && !hiddenBySubpage)
        )

    readonly property bool clickable:
        !hiddenByDeflation && (
            IslandState.mode === "hover" || (IslandState.mode === "controlCenter" && !hiddenBySubpage)
        )

    readonly property int baseFontSize: Math.max(28, Theme.fontSizeDisplay + 6)
    readonly property real targetFontSize: {
        if (IslandState.mode === "hover") return baseFontSize
        if (IslandState.mode === "controlCenter") return Theme.fontSizeMd + 2
        return Theme.fontSizeMd
    }

    property real visualFontSize: targetFontSize
    Behavior on visualFontSize {
        enabled: root.opacity > 0.05
        NumberAnimation { duration: Motion.morph; easing.type: Motion.curveExpo }
    }

    property real animDotOffset: idleDotOffset
    Behavior on animDotOffset {
        enabled: root.opacity > 0.05
        NumberAnimation { duration: Motion.morph; easing.type: Motion.curveExpo }
    }

    // 0.0 = centered (Idle / Hover) | 1.0 = top-left Control Center header slot (x = 22 inside 436px)
    // Stays locked at 1.0 across ControlCenter Main <-> Subpages so drilling into Audio/Wi-Fi/BT
    // fades out cleanly in place, and snaps silently to 0.0 while invisible when closing from a subpage.
    property real ccBlend: IslandState.mode === "controlCenter" ? 1.0 : 0.0
    Behavior on ccBlend {
        enabled: root.shown && root.opacity > 0.1
        NumberAnimation { duration: Motion.morph; easing.type: Motion.curveExpo }
    }

    // Mirrors ControlCenterMainPage's horizontal drill slide (0 <-> -14px) when entering/leaving subpages;
    // snaps silently back to 0 when closing straight from a subpage to Idle while invisible.
    property real subpageSlideX: (IslandState.mode === "controlCenter" && hiddenBySubpage) ? -14 : 0
    Behavior on subpageSlideX {
        enabled: IslandState.mode === "controlCenter" && (root.opacity > 0.01 || !root.hiddenBySubpage)
        NumberAnimation {
            duration: root.hiddenBySubpage ? Motion.ms(140) : Motion.morph
            easing.type: root.hiddenBySubpage ? Easing.OutQuad : Motion.curveExpo
        }
    }

    // Single monotonic vertical center across all 6 mode pairs; stays vertically centered inside
    // the capsule when contracting below idleHeight during fullscreen or auto-hide deflation.
    property real clockCenterY: {
        if (IslandState.mode === "controlCenter") return 31
        if (IslandState.mode === "hover") return root.hoverHeight * 0.5
        return root.idleHeight * 0.5
    }
    Behavior on clockCenterY {
        enabled: root.opacity > 0.05
        NumberAnimation { duration: Motion.morph; easing.type: Motion.curveExpo }
    }

    readonly property real effectiveCenterY: (IslandState.mode === "idle" && containerHeight < idleHeight)
        ? containerHeight * 0.5
        : clockCenterY

    readonly property real scaleFactor: visualFontSize / Math.max(1, baseFontSize)

    width: clockLabel.implicitWidth * scaleFactor
    height: clockLabel.implicitHeight * scaleFactor

    readonly property real nonCcCenterOffset: -(width + animDotOffset) * 0.5
    readonly property real ccCenterOffset: -controlCenterWidth * 0.5 + 22

    x: containerWidth * 0.5 + nonCcCenterOffset + (ccCenterOffset - nonCcCenterOffset) * ccBlend + subpageSlideX
    y: effectiveCenterY - height * 0.5

    opacity: 0.0
    visible: opacity > 0.01
    state: !shown ? "hidden" : (IslandState.mode === "controlCenter" ? "shownCC" : "shown")

    states: [
        State {
            name: "hidden"
            PropertyChanges { target: root; opacity: 0.0 }
        },
        State {
            name: "shown"
            PropertyChanges { target: root; opacity: 1.0 }
        },
        State {
            name: "shownCC"
            PropertyChanges { target: root; opacity: 1.0 }
        }
    ]

    transitions: [
        // Returning from a Control Center subpage -> Main page: match ControlCenterMainPage's 35ms pause
        // so "< Audio" / "< Wi-Fi" fades out cleanly before the clock fades in at top-left.
        Transition {
            from: "hidden"
            to: "shownCC"
            SequentialAnimation {
                PauseAnimation { duration: Motion.ms(35) }
                NumberAnimation { property: "opacity"; duration: Motion.ms(170); easing.type: Easing.OutCubic }
            }
        },
        Transition {
            from: "hidden"
            to: "shown"
            SequentialAnimation {
                PauseAnimation { duration: Motion.ms(40) }
                NumberAnimation { property: "opacity"; duration: Motion.fast; easing.type: Motion.curveOut }
            }
        },
        Transition {
            to: "hidden"
            NumberAnimation {
                property: "opacity"
                duration: IslandState.mode === "controlCenter" ? Motion.ms(85) : Motion.ms(65)
                easing.type: Easing.OutQuad
            }
        }
    ]

    Text {
        id: clockLabel
        anchors.centerIn: parent
        text: root.timeText
        color: Theme.fg
        font.family: Theme.displayFont
        font.pixelSize: root.baseFontSize
        font.weight: Font.DemiBold
        font.letterSpacing: -0.43
        scale: root.scaleFactor
    }

    MouseArea {
        anchors.fill: parent
        anchors.margins: -6
        enabled: root.clickable
        cursorShape: root.clickable ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: root.clicked()
    }
}
