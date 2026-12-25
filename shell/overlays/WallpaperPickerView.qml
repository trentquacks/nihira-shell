import QtQuick
import "../core"
import "../services"
import "../components"
import "wallpaper"

// Standalone Wallpaper Picker Coordinator (684px):
// - Pure borderless header (no breaklines) + layout switcher (Carousel / Grid)
// - Delegates rendering to WallpaperCarouselView & WallpaperGridView
// - Handles keyboard navigation, stationary-mouse input latch, and instant active-index sync
Item {
    id: root

    readonly property int layoutWidth: 684
    readonly property bool active: IslandState.mode === "wallpaperPicker"
    readonly property bool isGrid: (Config.wallpaper.layout || "horizontal") === "grid"

    property int selectedIndex: 0
    readonly property var items: WallpaperService.wallpapers || []
    readonly property bool usePathCarousel: !isGrid && items.length >= 3
    readonly property bool animateInner: active && opacity > 0.5

    readonly property int bodyHeight: {
        if (items.length === 0) return 152
        if (isGrid) {
            const rows = Math.ceil(items.length / 3)
            return Math.min(368, Math.max(180, rows * 154 + 24))
        }
        return 198
    }

    readonly property int desiredHeight: 50 + bodyHeight

    width: layoutWidth
    height: desiredHeight
    opacity: 0.0
    visible: active || opacity > 0.01
    state: active ? "active" : ""

    Behavior on height {
        enabled: root.animateInner
        NumberAnimation { duration: Motion.morph; easing.type: Motion.curveExpo }
    }

    states: State {
        name: "active"
        PropertyChanges { target: root; opacity: 1.0 }
    }

    transitions: [
        Transition {
            to: "active"
            SequentialAnimation {
                PauseAnimation { duration: Motion.ms(35) }
                NumberAnimation { property: "opacity"; duration: Motion.ms(150); easing.type: Easing.OutCubic }
            }
        },
        Transition {
            from: "active"
            NumberAnimation { property: "opacity"; duration: Motion.ms(85); easing.type: Easing.OutQuad }
        }
    ]

    // Input-mode latch: keyboard navigation disables hover until the pointer moves >4px in scene space
    property bool _keyboardMode: false
    property real _lastSceneX: -1
    property real _lastSceneY: -1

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
            Qt.callLater(function() { gridView.scrollToIndex(root.selectedIndex) })
        } else if (usePathCarousel) {
            Qt.callLater(function() { carouselView.syncIndex(root.selectedIndex, instant) })
        }
    }

    function moveSelection(delta) {
        const n = items.length
        if (n <= 0) return
        _keyboardMode = true
        if (usePathCarousel) {
            const nextIdx = carouselView.step(delta)
            if (nextIdx >= 0) selectedIndex = nextIdx
            return
        }
        selectedIndex = Math.max(0, Math.min(n - 1, selectedIndex + delta))
        _scrollToSelected(false)
    }

    function applyIndex(idx) {
        if (idx < 0 || idx >= items.length) return
        selectedIndex = idx
        WallpaperService.applyWallpaper(items[idx].path)
        IslandState.close()
    }

    function toggleLayout() {
        Config.wallpaper.layout = isGrid ? "horizontal" : "grid"
        _scrollToSelected(true)
    }

    onIsGridChanged: _scrollToSelected(true)

    onActiveChanged: {
        if (active) {
            _keyboardMode = false
            _lastSceneX = -1
            _lastSceneY = -1
            _syncActiveIndex(true)
            WallpaperService.refresh()
            root.forceActiveFocus()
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

        // Clean Borderless Header Bar (zero breaklines)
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

                    NihiraIcon {
                        anchors.centerIn: parent
                        name: "folder"
                        size: 14
                        color: folderHover.hovered ? Theme.fg : Theme.fgMuted

                        Behavior on color { ColorAnimation { duration: Motion.fast } }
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

                            NihiraIcon {
                                anchors.centerIn: parent
                                name: "carousel"
                                size: 14
                                color: !root.isGrid ? Theme.accent : Theme.fgDim

                                Behavior on color { ColorAnimation { duration: Motion.fast } }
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

                            NihiraIcon {
                                anchors.centerIn: parent
                                name: "grid"
                                size: 13
                                color: root.isGrid ? Theme.accent : Theme.fgDim

                                Behavior on color { ColorAnimation { duration: Motion.fast } }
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

        // Body Area (tracks animated picker height smoothly when switching Grid <-> Carousel)
        Item {
            width: parent.width
            height: Math.max(0, root.height - 50)
            clip: true

            // Empty State
            Column {
                visible: root.items.length === 0
                anchors.centerIn: parent
                spacing: 8

                NihiraIcon {
                    anchors.horizontalCenter: parent.horizontalCenter
                    name: "image"
                    size: 24
                    color: Theme.fgDim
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
                    width: Math.min(implicitWidth, root.layoutWidth - 64)
                    horizontalAlignment: Text.AlignHCenter
                    text: Config.wallpaper.directory || "~/.config/nihira-shell/wallpapers"
                    textFormat: Text.PlainText
                    color: Theme.fgMuted
                    font.family: Theme.monoFont
                    font.pixelSize: Theme.fontSizeXs
                    elide: Text.ElideMiddle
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

            WallpaperCarouselView {
                id: carouselView
                anchors.fill: parent
                items: root.items
                selectedIndex: root.selectedIndex
                isGrid: root.isGrid
                animateOpacity: root.animateInner
                onIndexPicked: idx => root.selectedIndex = idx
                onApplyRequested: idx => root.applyIndex(idx)
                onPointerMoved: (sx, sy, idx) => root._handlePointerMove(sx, sy, idx)
            }

            WallpaperGridView {
                id: gridView
                anchors.fill: parent
                items: root.items
                selectedIndex: root.selectedIndex
                shown: root.items.length > 0 && root.isGrid
                animateOpacity: root.animateInner
                onApplyRequested: idx => root.applyIndex(idx)
                onPointerMoved: (sx, sy, idx) => root._handlePointerMove(sx, sy, idx)
            }
        }
    }
}
