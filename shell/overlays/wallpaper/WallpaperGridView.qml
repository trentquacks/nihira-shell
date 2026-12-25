import QtQuick
import QtQuick.Effects
import Quickshell.Widgets
import "../../core"

// Compact 3-Column Cursor-Draggable Wallpaper Grid (borderless elevation + opacity focus).
// Releases delegates once hidden in Carousel mode so thumbnail VRAM stays minimal.
GridView {
    id: root

    required property var items
    required property int selectedIndex
    required property bool shown
    required property bool animateOpacity

    signal applyRequested(int idx)
    signal pointerMoved(real sceneX, real sceneY, int idx)

    function scrollToIndex(idx) {
        if (count > 0 && idx >= 0 && idx < count) {
            positionViewAtIndex(idx, GridView.Contain)
        }
    }

    opacity: shown ? 1.0 : 0.0
    visible: opacity > 0.01
    anchors.leftMargin: 16
    anchors.rightMargin: 10
    anchors.topMargin: 8
    anchors.bottomMargin: 10
    cellWidth: 218
    cellHeight: 154
    clip: true
    interactive: shown
    boundsBehavior: Flickable.DragAndOvershootBounds
    model: (shown || opacity > 0.01) ? items : []

    Behavior on opacity {
        enabled: root.animateOpacity
        NumberAnimation { duration: Motion.medium; easing.type: Motion.curveOut }
    }

    delegate: Item {
        id: gridCard
        required property var modelData
        required property int index
        readonly property bool isSel: index === root.selectedIndex

        width: 210
        height: 150
        z: isSel ? 2 : 1

        Item {
            width: 200
            height: 138
            anchors.horizontalCenter: parent.horizontalCenter
            y: gridCard.isSel ? 3 : 9
            scale: gridCard.isSel ? 1.04 : 0.94
            opacity: gridCard.isSel ? 1.0 : 0.45

            Behavior on y { NumberAnimation { duration: Motion.morph; easing.type: Motion.curveExpo } }
            Behavior on scale { NumberAnimation { duration: Motion.morph; easing.type: Motion.curveExpo } }
            Behavior on opacity { NumberAnimation { duration: Motion.medium; easing.type: Motion.curveOut } }

            RectangularShadow {
                anchors.fill: gridThumbClip
                radius: gridThumbClip.radius
                blur: 20
                spread: -2
                offset: Qt.vector2d(0, 8)
                color: Qt.rgba(0, 0, 0, 0.72)
                opacity: gridCard.isSel ? 1.0 : 0.0

                Behavior on opacity { NumberAnimation { duration: Motion.medium; easing.type: Motion.curveOut } }
            }

            ClippingRectangle {
                id: gridThumbClip
                width: parent.width
                height: 112
                radius: 14
                color: Theme.surfaceElevated

                Image {
                    anchors.fill: parent
                    source: gridCard.modelData.url
                    fillMode: Image.PreserveAspectCrop
                    sourceSize.width: 440
                    asynchronous: true
                    cache: true
                    smooth: true
                    mipmap: true
                }

                Rectangle {
                    visible: !!gridCard.modelData.active
                    width: 8
                    height: 8
                    radius: 4
                    color: Theme.accent
                    anchors.top: parent.top
                    anchors.right: parent.right
                    anchors.margins: 8
                }
            }

            Text {
                anchors.top: gridThumbClip.bottom
                anchors.topMargin: 7
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                text: gridCard.modelData.name
                textFormat: Text.PlainText
                color: gridCard.isSel ? Theme.fg : Theme.fgMuted
                font.family: Theme.bodyFont
                font.pixelSize: Theme.fontSizeXs + 1
                font.weight: gridCard.isSel ? Font.DemiBold : Font.Medium
                elide: Text.ElideRight

                Behavior on color { ColorAnimation { duration: Motion.fast } }
            }
        }

        HoverHandler {
            cursorShape: Qt.PointingHandCursor
            onPointChanged: {
                if (hovered) {
                    root.pointerMoved(point.scenePosition.x, point.scenePosition.y, gridCard.index)
                }
            }
        }

        TapHandler {
            onTapped: root.applyRequested(gridCard.index)
        }
    }
}
