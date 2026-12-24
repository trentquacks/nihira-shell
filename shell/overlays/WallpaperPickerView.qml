import QtQuick
import QtQuick.Effects
import Quickshell.Widgets
import "../core"
import "../services"

// Standalone Wallpaper Picker:
// - Horizontal mode (default): Endless Center-Focus Arch Carousel (Style A) powered by native PathView.
//   Supports cursor drag/flick, wheel, arrows, clicking side cards to center, clicking center / Enter to apply.
// - Grid mode: Compact 3-column borderless elevated grid with dimmed unselected cards.
Item {
    id: root

    readonly property int layoutWidth: 684
    readonly property bool active: IslandState.mode === "wallpaperPicker"
    readonly property bool isGrid: (Config.wallpaper.layout || "horizontal") === "grid"

    property int selectedIndex: 0
    readonly property var items: WallpaperService.wallpapers || []
    readonly property bool usePathCarousel: !isGrid && items.length >= 3

    readonly property int bodyHeight: {
        if (items.length === 0) return 152
        if (isGrid) {
            const rows = Math.ceil(items.length / 3)
            return Math.min(368, Math.max(180, rows * 154 + 28))
        }
        return 198
    }

    readonly property int desiredHeight: 50 + 1 + bodyHeight

    width: layoutWidth
    height: desiredHeight
    opacity: active ? 1.0 : 0.0
    visible: opacity > 0.01

    Behavior on height {
        enabled: root.active && root.opacity > 0.5
        NumberAnimation { duration: Motion.morph; easing.type: Motion.curveExpo }
    }

    Behavior on opacity {
        SequentialAnimation {
            PauseAnimation { duration: root.active ? Motion.ms(35) : 0 }
            NumberAnimation {
                duration: root.active ? Motion.ms(150) : Motion.ms(85)
                easing.type: root.active ? Easing.OutCubic : Easing.OutQuad
            }
        }
    }

    property bool _snapSilent: false
    // Input-mode latch: keyboard navigation disables hover indefinitely until the pointer
    // physically moves in scene/window coordinates (>4px), so stationary cursors never hijack focus.
    property bool _keyboardMode: false
    property real _lastSceneX: -1
    property real _lastSceneY: -1
    readonly property int carouselStepDuration: Motion.ms(145)

    function _handlePointerMove(sceneX, sceneY, idx) {
        if (_lastSceneX < 0) {
            _lastSceneX = sceneX
            _lastSceneY = sceneY
            return
        }
        const dist = Math.abs(sceneX - _lastSceneX) + Math.abs(sceneY - _lastSceneY)
        if (dist > 4) {
            _lastSceneX = sceneX
            _lastSceneY = sceneY
            _keyboardMode = false
            if (selectedIndex !== idx) {
                selectedIndex = idx
            }
        } else if (!_keyboardMode && selectedIndex !== idx && dist > 1) {
            _lastSceneX = sceneX
            _lastSceneY = sceneY
            selectedIndex = idx
        }
    }

    function _syncActiveIndex(instant) {
        let target = 0
        for (let i = 0; i < items.length; i++) {
            if (items[i].active) {
                target = i
                break
            }
        }
        selectedIndex = target
        _scrollToSelected(!!instant)
    }

    function _scrollToSelected(instant) {
        if (items.length <= 0) return
        if (isGrid) {
            gridView.positionViewAtIndex(selectedIndex, GridView.Contain)
        } else if (usePathCarousel) {
            if (instant) {
                _snapSilent = true
                pathCarousel.currentIndex = selectedIndex
                snapRestoreTimer.restart()
            } else if (pathCarousel.currentIndex !== selectedIndex) {
                pathCarousel.currentIndex = selectedIndex
            }
        }
    }

    Timer {
        id: snapRestoreTimer
        interval: 20
        repeat: false
        onTriggered: root._snapSilent = false
    }

    function moveSelection(delta) {
        const n = items.length
        if (n <= 0) return
        _keyboardMode = true
        if (usePathCarousel) {
            if (delta > 0) pathCarousel.incrementCurrentIndex()
            else if (delta < 0) pathCarousel.decrementCurrentIndex()
            selectedIndex = pathCarousel.currentIndex
            return
        }
        selectedIndex = Math.max(0, Math.min(n - 1, selectedIndex + delta))
        _scrollToSelected(false)
    }

    function applyIndex(idx) {
        if (idx < 0 || idx >= items.length) return
        selectedIndex = idx
        const chosen = items[idx]
        WallpaperService.applyWallpaper(chosen.path)
        IslandState.close()
    }

    function toggleLayout() {
        Config.wallpaper.layout = isGrid ? "horizontal" : "grid"
        _scrollToSelected(true)
    }

    onActiveChanged: {
        if (active) {
            _keyboardMode = false
            _lastSceneX = -1
            _lastSceneY = -1
            _syncActiveIndex(true)
            WallpaperService.refresh()
            focusTimer.restart()
        } else {
            focus = false
        }
    }

    Connections {
        target: WallpaperService
        function onWallpapersChanged() {
            if (root.active) root._syncActiveIndex(true)
        }
    }

    Timer {
        id: focusTimer
        interval: 15
        repeat: false
        onTriggered: {
            if (root.active) root.forceActiveFocus()
        }
    }

    Keys.onPressed: event => {
        if (event.key === Qt.Key_Escape) {
            IslandState.close()
            event.accepted = true
        } else if (event.key === Qt.Key_Right || event.key === Qt.Key_L) {
            moveSelection(1)
            event.accepted = true
        } else if (event.key === Qt.Key_Left || event.key === Qt.Key_H) {
            moveSelection(-1)
            event.accepted = true
        } else if (event.key === Qt.Key_Down || event.key === Qt.Key_J) {
            moveSelection(isGrid ? 3 : 1)
            event.accepted = true
        } else if (event.key === Qt.Key_Up || event.key === Qt.Key_K) {
            moveSelection(isGrid ? -3 : -1)
            event.accepted = true
        } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            applyIndex(selectedIndex)
            event.accepted = true
        } else if (event.key === Qt.Key_Tab) {
            toggleLayout()
            event.accepted = true
        }
    }

    Column {
        anchors.fill: parent
        spacing: 0

        // Clean Header Bar: Title + live counter on left; Folder + Horizontal/Grid toggle on right
        Item {
            width: parent.width
            height: 50

            Row {
                anchors.left: parent.left
                anchors.leftMargin: 20
                anchors.verticalCenter: parent.verticalCenter
                spacing: 8

                Text {
                    text: "Wallpapers"
                    color: Theme.fg
                    font.family: Theme.bodyFont
                    font.pixelSize: Theme.fontSizeMd
                    font.weight: Font.DemiBold
                    anchors.verticalCenter: parent.verticalCenter
                }

                Text {
                    text: root.items.length > 0 ? ((root.selectedIndex + 1) + " / " + root.items.length) : ""
                    color: Theme.fgDim
                    font.family: Theme.bodyFont
                    font.pixelSize: Theme.fontSizeXs + 1
                    font.weight: Font.Medium
                    anchors.verticalCenter: parent.verticalCenter
                }
            }

            Row {
                anchors.right: parent.right
                anchors.rightMargin: 16
                anchors.verticalCenter: parent.verticalCenter
                spacing: 8

                // Open standalone wallpapers folder button
                Rectangle {
                    width: 28
                    height: 28
                    radius: 9
                    color: folderHover.hovered ? Theme.surfaceHover : Theme.surface

                    Behavior on color { ColorAnimation { duration: Motion.fast } }

                    Text {
                        anchors.centerIn: parent
                        text: "\uf07c"
                        color: folderHover.hovered ? Theme.fg : Theme.fgMuted
                        font.family: Theme.iconFont
                        font.pixelSize: 12
                    }

                    HoverHandler { id: folderHover }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            WallpaperService.openFolder()
                            IslandState.close()
                        }
                    }
                }

                // Clean Horizontal / Grid layout switch
                Rectangle {
                    height: 28
                    width: layoutSwitchRow.implicitWidth + 6
                    radius: 9
                    color: Theme.surface

                    Row {
                        id: layoutSwitchRow
                        anchors.centerIn: parent
                        spacing: 2

                        Rectangle {
                            width: 28
                            height: 22
                            radius: 7
                            color: !root.isGrid ? Theme.surfaceElevated : "transparent"

                            Behavior on color { ColorAnimation { duration: Motion.fast } }

                            Text {
                                anchors.centerIn: parent
                                text: "\uf03a"
                                color: !root.isGrid ? Theme.accent : Theme.fgDim
                                font.family: Theme.iconFont
                                font.pixelSize: 11
                            }

                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: Config.wallpaper.layout = "horizontal"
                            }
                        }

                        Rectangle {
                            width: 28
                            height: 22
                            radius: 7
                            color: root.isGrid ? Theme.surfaceElevated : "transparent"

                            Behavior on color { ColorAnimation { duration: Motion.fast } }

                            Text {
                                anchors.centerIn: parent
                                text: "\uf009"
                                color: root.isGrid ? Theme.accent : Theme.fgDim
                                font.family: Theme.iconFont
                                font.pixelSize: 11
                            }

                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: Config.wallpaper.layout = "grid"
                            }
                        }
                    }
                }
            }
        }

        Rectangle {
            width: parent.width
            height: 1
            color: Qt.rgba(1, 1, 1, Theme.isLight ? 0.10 : 0.08)
        }

        // Body Area (tracks animated picker height smoothly when switching Grid <-> Carousel)
        Item {
            width: parent.width
            height: Math.max(0, root.height - 51)
            clip: true

            // Empty State
            Column {
                visible: root.items.length === 0
                anchors.centerIn: parent
                spacing: 8

                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: "\uf03e"
                    color: Theme.fgDim
                    font.family: Theme.iconFont
                    font.pixelSize: 22
                }

                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: WallpaperService.loading ? "Scanning wallpapers..." : "No wallpapers in folder"
                    color: Theme.fg
                    font.family: Theme.bodyFont
                    font.pixelSize: Theme.fontSizeSm + 1
                    font.weight: Font.DemiBold
                }

                Text {
                    visible: !WallpaperService.loading
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: Config.wallpaper.directory || "~/.config/nihira-shell/wallpapers"
                    textFormat: Text.PlainText
                    color: Theme.fgMuted
                    font.family: Theme.monoFont
                    font.pixelSize: Theme.fontSizeXs
                }

                Rectangle {
                    visible: !WallpaperService.loading
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: openLbl.implicitWidth + 24
                    height: 30
                    radius: 10
                    color: openHover.hovered ? Theme.accent : Theme.surfaceElevated

                    Behavior on color { ColorAnimation { duration: Motion.fast } }

                    Text {
                        id: openLbl
                        anchors.centerIn: parent
                        text: "Open Folder"
                        color: openHover.hovered ? Theme.accentText : Theme.fg
                        font.family: Theme.bodyFont
                        font.pixelSize: Theme.fontSizeXs + 1
                        font.weight: Font.DemiBold
                    }

                    HoverHandler { id: openHover }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            WallpaperService.openFolder()
                            IslandState.close()
                        }
                    }
                }
            }

            // Mode A1: Endless Center-Focus Arch Carousel (Style A via native PathView, 3+ wallpapers)
            Item {
                opacity: root.usePathCarousel ? 1.0 : 0.0
                visible: opacity > 0.01
                anchors.fill: parent

                Behavior on opacity {
                    enabled: root.active && root.opacity > 0.5
                    NumberAnimation { duration: Motion.medium; easing.type: Motion.curveOut }
                }

                PathView {
                    id: pathCarousel
                    anchors.fill: parent
                    model: root.items
                    pathItemCount: Math.min(5, root.items.length)
                    preferredHighlightBegin: 0.5
                    preferredHighlightEnd: 0.5
                    highlightRangeMode: PathView.StrictlyEnforceRange
                    highlightMoveDuration: root._snapSilent ? 0 : root.carouselStepDuration
                    snapMode: PathView.SnapToItem
                    interactive: true
                    dragMargin: 210
                    flickDeceleration: 950
                    maximumFlickVelocity: 4800

                    onCurrentIndexChanged: {
                        if (currentIndex >= 0 && currentIndex < root.items.length) {
                            root.selectedIndex = currentIndex
                        }
                    }

                    // Gentle Arch Path (Style A — constant 208px card spacing for 3, 4, or 5+ wallpapers):
                    // Far-left lowered & faded -> Left neighbor lowered -> Center elevated -> Right lowered -> Far-right faded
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

                        // Soft Gaussian elevation shadow blooming strictly as card rises to center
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
                                source: modelData.url
                                fillMode: Image.PreserveAspectCrop
                                sourceSize.width: 440
                                asynchronous: true
                                smooth: true
                                mipmap: true
                            }

                            // Subtle active dot in top-right corner
                            Rectangle {
                                visible: !!modelData.active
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
                            text: modelData.name
                            textFormat: Text.PlainText
                            color: pathDelegate.isCenter ? Theme.fg : Theme.fgMuted
                            opacity: 0.35 + pathDelegate.pFocus * 0.65
                            font.family: Theme.bodyFont
                            font.pixelSize: Theme.fontSizeXs + 1
                            font.weight: pathDelegate.isCenter ? Font.DemiBold : Font.Medium
                            elide: Text.ElideRight
                        }

                        HoverHandler {
                            cursorShape: Qt.PointingHandCursor
                        }

                        // Clicking a side wallpaper glides it smoothly up to center;
                        // clicking the centered wallpaper applies it!
                        TapHandler {
                            onTapped: {
                                if (pathDelegate.isCenter) {
                                    root.applyIndex(index)
                                } else {
                                    pathCarousel.currentIndex = index
                                }
                            }
                        }
                    }
                }

                // Snappy low-friction wheel stepping on the endless carousel
                property real _lastWheelMs: 0
                WheelHandler {
                    onWheel: event => {
                        const now = Date.now()
                        if (now - parent._lastWheelMs < 48) return
                        parent._lastWheelMs = now
                        const d = event.angleDelta.x !== 0 ? event.angleDelta.x : event.angleDelta.y
                        if (d < 0) pathCarousel.incrementCurrentIndex()
                        else if (d > 0) pathCarousel.decrementCurrentIndex()
                    }
                }

                // Soft left & right edge vignettes blending cleanly into capsule background
                Rectangle {
                    anchors.left: parent.left
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    width: 60
                    z: 20
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop { position: 0.0; color: Theme.bg }
                        GradientStop { position: 1.0; color: Qt.rgba(Theme.bg.r, Theme.bg.g, Theme.bg.b, 0.0) }
                    }
                }

                Rectangle {
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    width: 60
                    z: 20
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop { position: 0.0; color: Qt.rgba(Theme.bg.r, Theme.bg.g, Theme.bg.b, 0.0) }
                        GradientStop { position: 1.0; color: Theme.bg }
                    }
                }
            }

            // Mode A2: Fallback centered row when user has only 1–2 wallpapers
            Row {
                opacity: (!root.isGrid && root.items.length > 0 && root.items.length < 3) ? 1.0 : 0.0
                visible: opacity > 0.01
                anchors.centerIn: parent
                spacing: 20

                Behavior on opacity {
                    enabled: root.active && root.opacity > 0.5
                    NumberAnimation { duration: Motion.medium; easing.type: Motion.curveOut }
                }

                Repeater {
                    model: root.items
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
                                source: modelData.url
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
                            text: modelData.name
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
                                    root._handlePointerMove(point.scenePosition.x, point.scenePosition.y, index)
                                }
                            }
                        }
                        TapHandler {
                            onTapped: root.applyIndex(index)
                        }
                    }
                }
            }

            // Mode B: Compact 3-Column Cursor-Draggable Grid (borderless elevation + opacity)
            GridView {
                id: gridView
                opacity: (root.items.length > 0 && root.isGrid) ? 1.0 : 0.0
                visible: opacity > 0.01
                anchors.fill: parent
                anchors.leftMargin: 16
                anchors.rightMargin: 10
                anchors.topMargin: 12
                anchors.bottomMargin: 10
                cellWidth: 218
                cellHeight: 154
                clip: true
                interactive: root.isGrid
                boundsBehavior: Flickable.DragAndOvershootBounds
                model: root.items

                Behavior on opacity {
                    enabled: root.active && root.opacity > 0.5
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
                                source: modelData.url
                                fillMode: Image.PreserveAspectCrop
                                sourceSize.width: 420
                                asynchronous: true
                                smooth: true
                                mipmap: true
                            }

                            Rectangle {
                                visible: !!modelData.active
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
                            text: modelData.name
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
                                root._handlePointerMove(point.scenePosition.x, point.scenePosition.y, index)
                            }
                        }
                    }

                    TapHandler {
                        onTapped: root.applyIndex(index)
                    }
                }
            }
        }
    }
}
