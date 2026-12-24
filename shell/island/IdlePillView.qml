import QtQuick
import "../core"

// Minimal status indicator dots shown right beside SharedClock in idle mode only
Row {
    id: root

    property bool mediaActive: false
    property bool hasUnreadNotifications: false

    readonly property bool showMediaDot: Config.island.idleIndicators.mediaDot && mediaActive
    readonly property bool showDndDot: Config.island.idleIndicators.dndDot && Config.state.dnd
    readonly property bool showNotifDot: Config.island.idleIndicators.notificationDot && hasUnreadNotifications
    readonly property bool anyDot: showMediaDot || showDndDot || showNotifDot
    readonly property int extraWidth: anyDot ? (implicitWidth + 8) : 0

    spacing: 5
    visible: anyDot && opacity > 0.01

    // Subtle media playing dot
    Rectangle {
        visible: root.showMediaDot
        width: 6
        height: 6
        radius: 3
        color: Theme.accent
        anchors.verticalCenter: parent.verticalCenter
    }

    // Subtle Focus / DND dot
    Rectangle {
        visible: root.showDndDot
        width: 6
        height: 6
        radius: 3
        color: Theme.purple
        anchors.verticalCenter: parent.verticalCenter
    }

    // Subtle unread notification dot
    Rectangle {
        visible: root.showNotifDot
        width: 6
        height: 6
        radius: 3
        color: Theme.yellow
        anchors.verticalCenter: parent.verticalCenter
    }
}
