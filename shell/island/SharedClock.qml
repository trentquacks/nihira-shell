import QtQuick
import "../core"

// Shared-element clock that physically glides between IdlePill, HoverBar, and ControlCenter:
// - Screen-center-invariant horizontal path (zero quadratic boomerang on ControlCenter <-> Idle)
// - Single monotonic vertical center driver (zero downward arch or tail-end snap)
// - Continuous float GPU glyph scale (144fps sub-pixel morph, zero integer pixelSize stepping)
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

    signal clicked()

    readonly property bool shown:
        IslandState.mode === "idle" ||
        IslandState.mode === "hover" ||
        (IslandState.mode === "controlCenter" && !hiddenBySubpage)

    readonly property bool clickable:
        IslandState.mode === "hover" || (IslandState.mode === "controlCenter" && !hiddenBySubpage)

    readonly property int baseFontSize: Math.max(28, Theme.fontSizeDisplay + 6)
    readonly property real targetFontSize: {
        if (IslandState.mode === "hover") return baseFontSize
        if (IslandState.mode === "controlCenter") return Theme.fontSizeMd + 2
        return Theme.fontSizeMd
    }

    property real visualFontSize: targetFontSize
    Behavior on visualFontSize {
        NumberAnimation { duration: Motion.morph; easing.type: Motion.curveExpo }
    }

    property real animDotOffset: idleDotOffset
    Behavior on animDotOffset {
        NumberAnimation { duration: Motion.morph; easing.type: Motion.curveExpo }
    }

    // 0.0 = centered (Idle / Hover) | 1.0 = top-left Control Center header slot (x = 22 inside 436px)
    // Reset silently to 0.0 whenever hidden on a subpage so closing straight from a subpage
    // fades the clock back in dead-center instead of sliding in from the top-left corner.
    property real ccBlend: (IslandState.mode === "controlCenter" && !hiddenBySubpage) ? 1.0 : 0.0
    Behavior on ccBlend {
        enabled: root.shown && root.opacity > 0.1
        NumberAnimation { duration: Motion.morph; easing.type: Motion.curveExpo }
    }

    // Single monotonic vertical center across all 6 mode pairs (17px Idle <-> 41px Hover <-> 31px ControlCenter)
    property real clockCenterY: {
        if (IslandState.mode === "controlCenter") return 31
        if (IslandState.mode === "hover") return root.hoverHeight * 0.5
        return root.idleHeight * 0.5
    }
    Behavior on clockCenterY {
        NumberAnimation { duration: Motion.morph; easing.type: Motion.curveExpo }
    }

    readonly property real scaleFactor: visualFontSize / Math.max(1, baseFontSize)

    width: clockLabel.implicitWidth * scaleFactor
    height: clockLabel.implicitHeight * scaleFactor

    readonly property real nonCcCenterOffset: -(width + animDotOffset) * 0.5
    readonly property real ccCenterOffset: -controlCenterWidth * 0.5 + 22

    x: containerWidth * 0.5 + nonCcCenterOffset + (ccCenterOffset - nonCcCenterOffset) * ccBlend
    y: clockCenterY - height * 0.5

    opacity: shown ? 1.0 : 0.0
    visible: opacity > 0.01

    Behavior on opacity {
        NumberAnimation { duration: root.shown ? Motion.fast : Motion.ms(65); easing.type: Motion.curveOut }
    }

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
