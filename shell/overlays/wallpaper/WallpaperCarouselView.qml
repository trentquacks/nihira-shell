import QtQuick
import QtQuick.Effects
import Quickshell.Widgets
import "../../core"

// Horizontal Wallpaper Carousel:
// - 3+ wallpapers: Endless Center-Focus Arch PathView with smooth edge vignettes & wheel stepping
// - 1–2 wallpapers: Clean centered elevated row fallback
// Inactive layout releases delegates once faded out to keep thumbnail VRAM minimal.
Item {
    id: root

    required property var items
    required property int selectedIndex
    required property bool isGrid
    required property bool animateOpacity
    property int stepDuration: Motion.ms(145)

    signal indexPicked(int idx)
    signal applyRequested(int idx)
    signal pointerMoved(real sceneX, real sceneY, int idx)

    readonly property bool usePathCarousel: !isGrid && items.length >= 3
    readonly property bool useFewRow: !isGrid && items.length > 0 && items.length < 3
    property bool _snapSilent: false

    function syncIndex(idx, instant) {
        if (!usePathCarousel || items.length <= 0) return
        const target = Math.max(0, Math.min(items.length - 1, idx))
        if (instant) {
            _snapSilent = true
            pathCarousel.currentIndex = target
            snapRestoreTimer.restart()
        } else if (pathCarousel.currentIndex !== target) {
            pathCarousel.currentIndex = target
        }
    }

    function step(delta) {
        if (!usePathCarousel || items.length <= 0) return -1
        if (delta > 0) pathCarousel.incrementCurrentIndex()
        else if (delta < 0) pathCarousel.decrementCurrentIndex()
        return pathCarousel.currentIndex
    }

    Timer {
        id: snapRestoreTimer
        interval: 20
        repeat: false
        onTriggered: root._snapSilent = false
    }

    // Mode A1: Endless Center-Focus Arch Carousel (3+ wallpapers)
    Item {
        id: pathWrap
        opacity: root.usePathCarousel ? 1.0 : 0.0
        visible: opacity > 0.01
        anchors.fill: parent

        Behavior on opacity {
            enabled: root.animateOpacity
            NumberAnimation { duration: Motion.medium; easing.type: Motion.curveOut }
        }

        PathView {
            id: pathCarousel
            anchors.fill: parent
            model: (root.usePathCarousel || pathWrap.opacity > 0.01) ? root.items : []
            pathItemCount: Math.min(5, Math.max(1, model.length))
            preferredHighlightBegin: 0.5
            preferredHighlightEnd: 0.5
            highlightRangeMode: PathView.StrictlyEnforceRange
            highlightMoveDuration: root._snapSilent ? 0 : root.stepDuration
            snapMode: PathView.SnapToItem
            interactive: root.usePathCarousel
            dragMargin: 210
            flickDeceleration: 950
            maximumFlickVelocity: 4800

            onCurrentIndexChanged: {
                if (root.usePathCarousel && currentIndex >= 0 && currentIndex < root.items.length) {
                    root.indexPicked(currentIndex)
                }
            }

            // Gentle Arch Path (constant 208px card spacing for 3, 4, or 5+ wallpapers)
            readonly property real halfSpan: 208 * pathItemCount / 2
            path: Path {
                startX: pathCarousel.width / 2 - pathCarousel.halfSpan
                startY: 132
                PathAttribute { name: "itemScale"; value: 0.70 }
                PathAttribute { name: "itemOpacity"; value: 0.0 }
                PathAttribute { name: "itemZ"; value: 1 }
                PathAttribute { name: "itemFocus"; value: 0.0 }

                PathQuad {
                    x: pathCarousel.width / 2
                    y: 90
                    controlX: pathCarousel.width / 2 - pathCarousel.halfSpan * 0.48
                    controlY: 112
                }
                PathAttribute { name: "itemScale"; value: 1.08 }
                PathAttribute { name: "itemOpacity"; value: 1.0 }
                PathAttribute { name: "itemZ"; value: 10 }
                PathAttribute { name: "itemFocus"; value: 1.0 }

                PathQuad {
                    x: pathCarousel.width / 2 + pathCarousel.halfSpan
                    y: 132
                    controlX: pathCarousel.width / 2 + pathCarousel.halfSpan * 0.48
                    controlY: 112
                }
                PathAttribute { name: "itemScale"; value: 0.70 }
                PathAttribute { name: "itemOpacity"; value: 0.0 }
                PathAttribute { name: "itemZ"; value: 1 }
                PathAttribute { name: "itemFocus"; value: 0.0 }
            }

            delegate: Item {
                id: pathDelegate
                required property var modelData
                required property int index

                readonly property real pScale: PathView.itemScale !== undefined ? PathView.itemScale : 1.0
                readonly property real pOpacity: PathView.itemOpacity !== undefined ? PathView.itemOpacity : 1.0
                readonly property real pFocus: PathView.itemFocus !== undefined ? PathView.itemFocus : 0.0
                readonly property bool isCenter: PathView.isCurrentItem

                width: 210
                height: 146
                scale: pScale
                opacity: pOpacity
                z: PathView.itemZ !== undefined ? PathView.itemZ : 1

                RectangularShadow {
                    anchors.fill: pathThumbClip
                    radius: pathThumbClip.radius
                    blur: 22
                    spread: -2
                    offset: Qt.vector2d(0, 10)
                    color: Qt.rgba(0, 0, 0, 0.78)
                    opacity: Math.max(0, (pathDelegate.pFocus - 0.35) / 0.65)
                }

                ClippingRectangle {
                    id: pathThumbClip
                    width: parent.width
                    height: 118
                    radius: 15
                    color: Theme.surfaceElevated

                    Image {
                        anchors.fill: parent
                        source: pathDelegate.modelData.url
                        fillMode: Image.PreserveAspectCrop
                        sourceSize.width: 440
                        asynchronous: true
                        cache: true
                        smooth: true
                        mipmap: true
                    }

                    Rectangle {
                        visible: !!pathDelegate.modelData.active
                        width: 8
                        height: 8
                        radius: 4
                        color: Theme.accent
                        anchors.top: parent.top
                        anchors.right: parent.right
                        anchors.margins: 9
                    }
                }

                Text {
                    anchors.top: pathThumbClip.bottom
                    anchors.topMargin: 8
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    text: pathDelegate.modelData.name
                    textFormat: Text.PlainText
                    color: pathDelegate.isCenter ? Theme.fg : Theme.fgMuted
                    opacity: 0.35 + pathDelegate.pFocus * 0.65
                    font.family: Theme.bodyFont
                    font.pixelSize: Theme.fontSizeXs + 1
                    font.weight: pathDelegate.isCenter ? Font.DemiBold : Font.Medium
                    elide: Text.ElideRight
                }

                HoverHandler { cursorShape: Qt.PointingHandCursor }

                TapHandler {
                    onTapped: {
                        if (pathDelegate.isCenter) {
                            root.applyRequested(pathDelegate.index)
                        } else {
                            pathCarousel.currentIndex = pathDelegate.index
                        }
                    }
                }
            }
        }

        // Snappy low-friction wheel stepping on the endless carousel
        property real _lastWheelMs: 0
        WheelHandler {
            enabled: root.usePathCarousel
            onWheel: event => {
                const now = Date.now()
                if (now - pathWrap._lastWheelMs < 48) return
                pathWrap._lastWheelMs = now
                const d = event.angleDelta.x !== 0 ? event.angleDelta.x : event.angleDelta.y
                if (d < 0) pathCarousel.incrementCurrentIndex()
                else if (d > 0) pathCarousel.decrementCurrentIndex()
            }
        }

        // Soft left & right edge vignettes in solid mode only (glass mode uses PathView's native alpha fade so blur stays seamless!)
        Rectangle {
            visible: !Theme.isGlass
            anchors.left: parent.left
            anchors.leftMargin: Theme.borderWidth
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            anchors.bottomMargin: Theme.borderWidth
            width: 56
            z: 20
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.0; color: Theme.bg }
                GradientStop { position: 1.0; color: Qt.rgba(Theme.bg.r, Theme.bg.g, Theme.bg.b, 0.0) }
            }
        }

        Rectangle {
            visible: !Theme.isGlass
            anchors.right: parent.right
            anchors.rightMargin: Theme.borderWidth
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            anchors.bottomMargin: Theme.borderWidth
            width: 56
            z: 20
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.0; color: Qt.rgba(Theme.bg.r, Theme.bg.g, Theme.bg.b, 0.0) }
                GradientStop { position: 1.0; color: Theme.bg }
            }
        }
    }

    // Mode A2: Centered row fallback when user has 1–2 wallpapers
    Row {
        id: fewRow
        opacity: root.useFewRow ? 1.0 : 0.0
        visible: opacity > 0.01
        anchors.centerIn: parent
        spacing: 20

        Behavior on opacity {
            enabled: root.animateOpacity
            NumberAnimation { duration: Motion.medium; easing.type: Motion.curveOut }
        }

        Repeater {
            model: (root.useFewRow || fewRow.opacity > 0.01) ? root.items : []
            delegate: Item {
                id: fewCard
                required property var modelData
                required property int index
                readonly property bool isSel: index === root.selectedIndex

                width: 210
                height: 146
                scale: isSel ? 1.05 : 0.92
                opacity: isSel ? 1.0 : 0.48
                y: isSel ? -4 : 6

                Behavior on scale { NumberAnimation { duration: Motion.morph; easing.type: Motion.curveExpo } }
                Behavior on opacity { NumberAnimation { duration: Motion.medium; easing.type: Motion.curveOut } }
                Behavior on y { NumberAnimation { duration: Motion.morph; easing.type: Motion.curveExpo } }

                RectangularShadow {
                    anchors.fill: fewThumb
                    radius: fewThumb.radius
                    blur: 20
                    spread: -2
                    offset: Qt.vector2d(0, 8)
                    color: Qt.rgba(0, 0, 0, 0.72)
                    opacity: fewCard.isSel ? 1.0 : 0.0
                    Behavior on opacity { NumberAnimation { duration: Motion.medium } }
                }

                ClippingRectangle {
                    id: fewThumb
                    width: parent.width
                    height: 118
                    radius: 15
                    color: Theme.surfaceElevated

                    Image {
                        anchors.fill: parent
                        source: fewCard.modelData.url
                        fillMode: Image.PreserveAspectCrop
                        sourceSize.width: 440
                        asynchronous: true
                        smooth: true
                        mipmap: true
                    }
                }

                Text {
                    anchors.top: fewThumb.bottom
                    anchors.topMargin: 8
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    text: fewCard.modelData.name
                    textFormat: Text.PlainText
                    color: fewCard.isSel ? Theme.fg : Theme.fgMuted
                    font.family: Theme.bodyFont
                    font.pixelSize: Theme.fontSizeXs + 1
                    font.weight: fewCard.isSel ? Font.DemiBold : Font.Medium
                    elide: Text.ElideRight
                }

                HoverHandler {
                    cursorShape: Qt.PointingHandCursor
                    onPointChanged: {
                        if (hovered) {
                            root.pointerMoved(point.scenePosition.x, point.scenePosition.y, fewCard.index)
                        }
                    }
                }
                TapHandler {
                    onTapped: root.applyRequested(fewCard.index)
                }
            }
        }
    }
}
