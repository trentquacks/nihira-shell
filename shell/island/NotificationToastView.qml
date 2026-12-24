import QtQuick
import Quickshell
import Quickshell.Widgets
import "../core"
import "../services"

// Clean, flat, borderless in-island notification toast.
// Laid out at its fixed final width (416px) so text never re-wraps mid-expansion.
Item {
    id: root

    readonly property int layoutWidth: 416
    readonly property bool active: IslandState.mode === "notification" && NotificationService.activeToast !== null
    readonly property var entry: NotificationService.activeToast

    readonly property int desiredHeight: entry ? Math.max(76, contentCol.implicitHeight + 34) : 76

    width: layoutWidth
    height: desiredHeight
    opacity: active ? 1.0 : 0.0
    visible: opacity > 0.01

    Behavior on opacity {
        SequentialAnimation {
            PauseAnimation { duration: root.active ? Motion.ms(35) : 0 }
            NumberAnimation {
                duration: root.active ? Motion.ms(150) : Motion.ms(85)
                easing.type: root.active ? Easing.OutCubic : Easing.OutQuad
            }
        }
    }

    function resolveMediaSource(raw) {
        if (!raw) return ""
        const s = String(raw).trim()
        if (s === "") return ""
        if (s.startsWith("file://") || s.startsWith("image://qsimage/")) return s
        if (s.startsWith("/")) return "file://" + s
        if (s.startsWith("image://icon/")) {
            const inner = s.slice("image://icon/".length)
            if (inner.startsWith("/")) return "file://" + inner
            if (inner.startsWith("file://")) return inner
            return Quickshell.hasThemeIcon(inner) ? s : ""
        }
        return Quickshell.hasThemeIcon(s) ? Quickshell.iconPath(s, true) : ""
    }

    readonly property string resolvedIconSource: {
        if (!entry) return ""
        const fromImg = resolveMediaSource(entry.image)
        if (fromImg !== "") return fromImg
        return resolveMediaSource(entry.appIcon)
    }

    // Thin flat red indicator strip on left ONLY for critical urgency
    Rectangle {
        visible: root.entry && !!root.entry.critical
        anchors.left: parent.left
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.margins: 12
        width: 3
        radius: 1.5
        color: Theme.red
    }

    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        cursorShape: Qt.PointingHandCursor
        onClicked: mouse => {
            if (mouse.button === Qt.RightButton) {
                NotificationService.dismissEntry(root.entry)
            } else {
                IslandState.openMode("controlCenter")
            }
        }
    }

    Row {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        anchors.leftMargin: (root.entry && root.entry.critical) ? 24 : 18
        anchors.rightMargin: 18
        spacing: 14

        // App icon / screenshot preview thumbnail (true rounded clip via ClippingRectangle)
        ClippingRectangle {
            width: 44
            height: 44
            radius: 12
            color: (root.entry && root.entry.critical) ? Theme.red : Theme.surfaceElevated
            anchors.top: parent.top
            anchors.topMargin: 1

            Image {
                id: notifImg
                anchors.fill: parent
                source: root.resolvedIconSource
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                cache: false
                smooth: true
                mipmap: true
                visible: root.resolvedIconSource !== "" && status === Image.Ready && implicitWidth > 0
            }

            Text {
                anchors.centerIn: parent
                visible: !notifImg.visible
                text: (root.entry && root.entry.critical) ? "\uf071" : "\uf0f3"
                color: (root.entry && root.entry.critical) ? "#ffffff" : Theme.accent
                font.family: Theme.iconFont
                font.pixelSize: 16
            }
        }

        // Right content block (fixed final width from frame 0 -> continuous bump-free morph)
        Column {
            id: contentCol
            width: root.layoutWidth - ((root.entry && root.entry.critical) ? 24 : 18) - 18 - 44 - 14
            spacing: 4

            // Top line: Summary + subtle app name on right
            Item {
                width: parent.width
                height: summaryText.implicitHeight

                Text {
                    id: summaryText
                    anchors.left: parent.left
                    anchors.right: appMetaText.left
                    anchors.rightMargin: 10
                    text: root.entry ? root.entry.summary : ""
                    textFormat: Text.PlainText
                    color: Theme.fg
                    font.family: Theme.bodyFont
                    font.pixelSize: Theme.fontSizeSm + 1
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                }

                Text {
                    id: appMetaText
                    anchors.right: parent.right
                    anchors.baseline: summaryText.baseline
                    text: root.entry ? root.entry.appName : ""
                    textFormat: Text.PlainText
                    color: Theme.fgDim
                    font.family: Theme.bodyFont
                    font.pixelSize: Theme.fontSizeXs
                    font.weight: Font.Medium
                }
            }

            // Body (up to 2 smooth wrapped lines)
            Text {
                visible: text !== ""
                width: parent.width
                text: root.entry ? root.entry.body : ""
                textFormat: Text.PlainText
                color: Theme.fgMuted
                font.family: Theme.bodyFont
                font.pixelSize: Theme.fontSizeSm
                font.weight: Font.Medium
                wrapMode: Text.WordWrap
                maximumLineCount: 2
                elide: Text.ElideRight
                lineHeight: 1.25
            }

            // Optional flat borderless action buttons
            Row {
                visible: root.entry && root.entry.actions && root.entry.actions.length > 0
                spacing: 8
                topPadding: 6

                Repeater {
                    model: (root.entry && root.entry.actions) ? root.entry.actions : []

                    delegate: Rectangle {
                        required property var modelData

                        height: 26
                        width: Math.max(64, actLabel.implicitWidth + 20)
                        radius: 10
                        color: actHover.hovered ? Theme.accent : Theme.surfaceElevated

                        Behavior on color {
                            ColorAnimation { duration: Motion.fast }
                        }

                        Text {
                            id: actLabel
                            anchors.centerIn: parent
                            text: modelData.text
                            color: actHover.hovered ? Theme.accentText : Theme.fg
                            font.family: Theme.bodyFont
                            font.pixelSize: Theme.fontSizeXs + 1
                            font.weight: Font.DemiBold
                        }

                        HoverHandler { id: actHover }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: NotificationService.invokeAction(root.entry, modelData)
                        }
                    }
                }
            }
        }
    }
}
