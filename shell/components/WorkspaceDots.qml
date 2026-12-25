import QtQuick
import "../core"
import "../services"

// Style 5 — Numbered Mini Dynamic Island Workspace Dots:
// Each dot is a persistent mini Dynamic Island (integer Repeater model -> zero delegate recreation!):
// - Unselected: quiet collapsed dot
// - Selected: smoothly inflates in width & height, blooms into Theme.accent, and reveals the workspace digit inside
// - Deselected: fades the digit out, deflates back into a dot, and drains its accent color
Row {
    id: root

    property int displayedWorkspaceId: HyprlandService.activeWorkspaceId
    property real dotDiameter: 8
    property real activeWidth: 26
    property real activeHeight: 16
    property real dotSpacing: 7
    property int digitPixelSize: 10
    property bool fromBar: false
    property bool animateTransitions: true

    // Constant steady-state dimensions (sum of inflating + deflating widths stays invariant!)
    readonly property int slotCount: HyprlandService.slotCount
    readonly property real steadyWidth: activeWidth + Math.max(0, slotCount - 1) * dotDiameter + Math.max(0, slotCount - 1) * dotSpacing

    spacing: dotSpacing
    height: activeHeight

    function _mixColor(c1, c2, t) {
        const k = Math.max(0, Math.min(1, t))
        return Qt.rgba(
            c1.r + (c2.r - c1.r) * k,
            c1.g + (c2.g - c1.g) * k,
            c1.b + (c2.b - c1.b) * k,
            c1.a + (c2.a - c1.a) * k
        )
    }

    Repeater {
        model: root.slotCount

        delegate: Item {
            id: slotItem
            required property int index

            readonly property int wsId: index + 1
            readonly property bool isActive: wsId === root.displayedWorkspaceId
            readonly property var wsInfo: HyprlandService.workspaceStateMap[wsId]
            readonly property bool isOccupied: !!(wsInfo && wsInfo.occupied)
            readonly property bool isUrgent: !!(wsInfo && wsInfo.urgent)

            // Single unified 0..1 scalar driving 2D inflate/deflate, color bloom/drain, and inner digit reveal
            property real expandT: isActive ? 1.0 : 0.0
            Behavior on expandT {
                enabled: root.animateTransitions
                NumberAnimation { duration: Motion.ms(310); easing.type: Motion.curveExpo }
            }

            readonly property color collapsedColor: {
                if (isUrgent) return Theme.red
                if (slotHover.hovered) return Theme.fgMuted
                if (isOccupied) return Qt.rgba(Theme.fg.r, Theme.fg.g, Theme.fg.b, 0.48)
                return Qt.rgba(Theme.fg.r, Theme.fg.g, Theme.fg.b, 0.18)
            }

            readonly property real numProgress: Math.max(0.0, Math.min(1.0, (expandT - 0.35) / 0.55))

            width: root.dotDiameter + (root.activeWidth - root.dotDiameter) * expandT
            height: root.activeHeight

            Rectangle {
                anchors.centerIn: parent
                width: parent.width
                height: root.dotDiameter + (root.activeHeight - root.dotDiameter) * slotItem.expandT
                radius: Math.min(width, height) * 0.5
                color: root._mixColor(slotItem.collapsedColor, Theme.accent, Math.pow(slotItem.expandT, 0.80))

                Behavior on color {
                    enabled: slotItem.expandT <= 0.01
                    ColorAnimation { duration: Motion.fast }
                }

                Text {
                    anchors.centerIn: parent
                    text: String(slotItem.wsId)
                    color: Theme.accentText
                    font.family: Theme.displayFont
                    font.pixelSize: root.digitPixelSize
                    font.weight: Font.Bold
                    opacity: slotItem.numProgress
                    scale: 0.65 + 0.35 * slotItem.numProgress
                    visible: slotItem.numProgress > 0.01
                }
            }

            HoverHandler { id: slotHover }
            MouseArea {
                anchors.fill: parent
                anchors.margins: -4
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    if (root.fromBar) {
                        HyprlandService.switchWorkspaceFromBar(slotItem.wsId)
                    } else {
                        HyprlandService.switchWorkspace(slotItem.wsId)
                    }
                }
            }
        }
    }
}
