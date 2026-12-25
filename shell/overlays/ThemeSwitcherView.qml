import QtQuick
import QtQuick.Effects
import Quickshell.Widgets
import "../core"
import "../services"
import "../components"

// Theme Switcher — Option A (144fps Unified GPU focusT + Calm Unselected Rows + Seamless Gradient)
// - Uses a persistent Flickable + Column + Repeater (zero dynamic ListView delegate recycling/incubation
//   while scrolling, filtering, or closing!).
// - Active state binds reactively to Config so switching themes never destroys or rebuilds cards.
Item {
    id: root

    readonly property int layoutWidth: 464
    readonly property bool active: IslandState.mode === "themePicker"

    property string query: ""
    property int selectedIndex: 0
    // Input-mode latch: once keyboard navigation is used, mouse hover stays ignored
    // until the cursor physically moves >4px in root coordinates.
    property bool _keyboardMode: false
    property real _lastMouseX: -1
    property real _lastMouseY: -1

    readonly property var allThemes: ThemeService.themes || []

    function _matchesTheme(t, qTrim) {
        if (!t) return false
        if (qTrim === "") return true
        return (t.name || "").toLowerCase().indexOf(qTrim) >= 0 ||
               (t.id || "").toLowerCase().indexOf(qTrim) >= 0
    }

    // Indices into allThemes matching current search query (preserves delegate identity on every keystroke)
    readonly property var matchingIndices: {
        const list = allThemes
        const q = (query || "").trim().toLowerCase()
        const out = []
        for (let i = 0; i < list.length; i++) {
            if (_matchesTheme(list[i], q)) {
                out.push(i)
            }
        }
        return out
    }

    readonly property int listHeight: {
        const n = matchingIndices.length
        if (n === 0) return 60
        const visibleRows = Math.min(5, n)
        const compactCount = Math.max(0, visibleRows - 1)
        return 92 + compactCount * 54 + Math.max(0, visibleRows - 1) * 6 + 20
    }

    readonly property int desiredHeight: 52 + listHeight

    width: layoutWidth
    height: desiredHeight
    opacity: 0.0
    visible: active || opacity > 0.01
    state: active ? "active" : ""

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

    function _mixColor(c1, c2, t) {
        return Qt.rgba(
            c1.r + (c2.r - c1.r) * t,
            c1.g + (c2.g - c1.g) * t,
            c1.b + (c2.b - c1.b) * t,
            c1.a + (c2.a - c1.a) * t
        )
    }

    function _isThemeActive(t) {
        if (!t) return false
        if (t.id === "wallpaper") return !!Config.appearance.accentFromWallpaper
        return !Config.appearance.accentFromWallpaper && t.id === Config.appearance.theme
    }

    function ensureSelectedVisible(instant) {
        const n = matchingIndices.length
        if (n <= 0 || themeFlickable.height <= 0) return
        const idx = Math.max(0, Math.min(n - 1, selectedIndex))
        const rowStride = 54 + 6
        const selTop = idx * rowStride
        const selBottom = selTop + 92
        const totalH = 92 + Math.max(0, n - 1) * rowStride
        const maxY = Math.max(0, totalH - themeFlickable.height)

        let targetY = themeFlickable.contentY
        if (selTop < targetY) {
            targetY = selTop
        } else if (selBottom > targetY + themeFlickable.height) {
            targetY = selBottom - themeFlickable.height
        }
        targetY = Math.max(0, Math.min(maxY, targetY))

        scrollAnim.stop()
        if (instant) {
            themeFlickable.contentY = targetY
        } else if (Math.abs(targetY - themeFlickable.contentY) > 0.5) {
            scrollAnim.from = themeFlickable.contentY
            scrollAnim.to = targetY
            scrollAnim.restart()
        }
    }

    function _syncToActiveTheme() {
        const indices = matchingIndices
        for (let i = 0; i < indices.length; i++) {
            const t = allThemes[indices[i]]
            if (_isThemeActive(t)) {
                selectedIndex = i
                ensureSelectedVisible(true)
                return
            }
        }
        selectedIndex = 0
        ensureSelectedVisible(true)
    }

    function moveSelection(delta) {
        const n = matchingIndices.length
        if (n <= 0) return
        _keyboardMode = true
        selectedIndex = Math.max(0, Math.min(n - 1, selectedIndex + delta))
        ensureSelectedVisible(false)
    }

    function applySelected() {
        if (selectedIndex >= 0 && selectedIndex < matchingIndices.length) {
            const chosen = allThemes[matchingIndices[selectedIndex]]
            if (chosen) {
                ThemeService.applyTheme(chosen.id)
                IslandState.close()
            }
        }
    }

    onActiveChanged: {
        if (active) {
            _keyboardMode = false
            _lastMouseX = -1
            _lastMouseY = -1
            query = ""
            themeSearchInput.text = ""
            ThemeService.refresh()
            _syncToActiveTheme()
            themeSearchInput.forceActiveFocus()
            focusTimer.restart()
        } else {
            scrollAnim.stop()
            themeSearchInput.focus = false
        }
    }

    Keys.onPressed: event => {
        if (root.active && event.key === Qt.Key_Escape) {
            IslandState.close()
            event.accepted = true
        }
    }

    Connections {
        target: ThemeService
        function onThemesChanged() {
            if (root.active && root.query === "") {
                root._syncToActiveTheme()
            }
        }
    }

    Timer {
        id: focusTimer
        interval: 15
        repeat: false
        onTriggered: {
            if (root.active) themeSearchInput.forceActiveFocus()
        }
    }

    NumberAnimation {
        id: scrollAnim
        target: themeFlickable
        property: "contentY"
        duration: Motion.fast
        easing.type: Motion.curveOut
    }

    Column {
        anchors.fill: parent
        spacing: 0

        // Borderless Search Header + Counter (zero breaklines)
        Item {
            width: parent.width
            height: 52

            Row {
                anchors.fill: parent
                anchors.leftMargin: 18
                anchors.rightMargin: 18
                spacing: 12

                NihiraIcon {
                    anchors.verticalCenter: parent.verticalCenter
                    name: "search"
                    size: 15
                    color: root.query !== "" ? Theme.accent : Theme.fgMuted

                    Behavior on color { ColorAnimation { duration: Motion.fast } }
                }

                Item {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - 24 - counterText.implicitWidth - 24
                    height: 30

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.left: parent.left
                        visible: themeSearchInput.text === ""
                        text: "Search themes..."
                        color: Theme.fgDim
                        font.family: Theme.bodyFont
                        font.pixelSize: Theme.fontSizeMd
                        font.weight: Font.Medium
                    }

                    TextInput {
                        id: themeSearchInput
                        anchors.fill: parent
                        verticalAlignment: TextInput.AlignVCenter
                        color: Theme.fg
                        selectionColor: Theme.accent
                        selectedTextColor: Theme.accentText
                        font.family: Theme.bodyFont
                        font.pixelSize: Theme.fontSizeMd
                        font.weight: Font.Medium
                        clip: true

                        onTextChanged: {
                            root.query = text
                            root.selectedIndex = 0
                            root.ensureSelectedVisible(true)
                        }

                        Keys.onPressed: event => {
                            if (event.key === Qt.Key_Escape) {
                                if (themeSearchInput.text !== "") {
                                    themeSearchInput.text = ""
                                } else {
                                    IslandState.close()
                                }
                                event.accepted = true
                            } else if (event.key === Qt.Key_Down || (event.key === Qt.Key_J && (event.modifiers & Qt.ControlModifier)) || (event.key === Qt.Key_N && (event.modifiers & Qt.ControlModifier))) {
                                root.moveSelection(1)
                                event.accepted = true
                            } else if (event.key === Qt.Key_Up || (event.key === Qt.Key_K && (event.modifiers & Qt.ControlModifier)) || (event.key === Qt.Key_P && (event.modifiers & Qt.ControlModifier))) {
                                root.moveSelection(-1)
                                event.accepted = true
                            } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                                root.applySelected()
                                event.accepted = true
                            }
                        }
                    }
                }

                Text {
                    id: counterText
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.matchingIndices.length > 0
                        ? ((root.selectedIndex + 1) + "/" + root.matchingIndices.length)
                        : "0/0"
                    color: Theme.fgDim
                    font.family: Theme.bodyFont
                    font.pixelSize: Theme.fontSizeXs + 1
                    font.weight: Font.Medium
                }
            }
        }

        // Persistent Theme List (zero dynamic delegate incubation/destruction)
        Item {
            width: parent.width
            height: root.listHeight

            Text {
                visible: root.matchingIndices.length === 0
                anchors.centerIn: parent
                text: ThemeService.loading ? "Loading themes..." : "No matching themes"
                color: Theme.fgMuted
                font.family: Theme.bodyFont
                font.pixelSize: Theme.fontSizeSm
                font.weight: Font.Medium
            }

            Flickable {
                id: themeFlickable
                visible: root.matchingIndices.length > 0
                anchors.fill: parent
                anchors.margins: 10
                contentWidth: width
                contentHeight: themeCol.implicitHeight
                clip: true
                boundsBehavior: Flickable.StopAtBounds

                onMovementStarted: scrollAnim.stop()

                Column {
                    id: themeCol
                    width: themeFlickable.width
                    spacing: 6

                    Repeater {
                        model: root.allThemes

                        delegate: Item {
                            id: rowWrapper
                            required property var modelData
                            required property int index

                            readonly property int matchPos: root.matchingIndices.indexOf(index)
                            readonly property bool matches: matchPos >= 0
                            readonly property bool isSel: matches && matchPos === root.selectedIndex
                            readonly property bool isActive: root._isThemeActive(modelData)

                            visible: matches

                            // Single unified scalar driving EVERY transition in perfect frame-locked sync!
                            property real focusT: isSel ? 1.0 : 0.0
                            Behavior on focusT {
                                NumberAnimation { duration: Motion.morph; easing.type: Motion.curveExpo }
                            }

                            readonly property color targetSurface: (modelData.colors && modelData.colors.surfaceElevated)
                                ? modelData.colors.surfaceElevated
                                : Theme.surfaceElevated
                            readonly property color targetAccent: (modelData.colors && modelData.colors.accent)
                                ? modelData.colors.accent
                                : Theme.accent
                            readonly property color targetFg: (modelData.colors && modelData.colors.fg)
                                ? modelData.colors.fg
                                : Theme.fg
                            readonly property var cardSwatches: (modelData.swatches && modelData.swatches.length > 0)
                                ? modelData.swatches
                                : []

                            // Live interpolated card background (calm neutral when unselected -> theme surface when selected)
                            readonly property color liveBg: root._mixColor(Theme.surface, targetSurface, focusT)

                            width: themeCol.width
                            height: Math.round(54 + focusT * 38)
                            z: isSel ? 2 : 1

                            // Soft elevation shadow blooms with focusT
                            RectangularShadow {
                                anchors.fill: themeCard
                                radius: themeCard.radius
                                blur: 18
                                spread: -2
                                offset: Qt.vector2d(0, 6)
                                color: Qt.rgba(0, 0, 0, 0.58)
                                opacity: rowWrapper.focusT
                            }

                            ClippingRectangle {
                                id: themeCard
                                anchors.fill: parent
                                radius: 15
                                color: rowWrapper.liveBg
                                opacity: 0.56 + rowWrapper.focusT * 0.44

                                // Right-side wallpaper preview:
                                // Opacity is applied ONLY to the Image while the gradient mask stays permanently opaque,
                                // making a left-edge seam mathematically impossible on every frame!
                                Item {
                                    readonly property bool hasWp: !!(modelData.lastWallpaper && modelData.lastWallpaper !== "")
                                    anchors.top: parent.top
                                    anchors.bottom: parent.bottom
                                    anchors.right: parent.right
                                    width: parent.width * 0.68
                                    visible: hasWp && rowWrapper.focusT > 0.005

                                    Image {
                                        anchors.fill: parent
                                        source: modelData.lastWallpaper || ""
                                        fillMode: Image.PreserveAspectCrop
                                        sourceSize.width: 360
                                        asynchronous: true
                                        smooth: true
                                        mipmap: true
                                        opacity: rowWrapper.focusT
                                    }

                                    // Permanently opaque-left gradient mask bound to exact liveBg RGB
                                    Rectangle {
                                        anchors.fill: parent
                                        gradient: Gradient {
                                            orientation: Gradient.Horizontal
                                            GradientStop { position: 0.0;  color: rowWrapper.liveBg }
                                            GradientStop { position: 0.22; color: Qt.rgba(rowWrapper.liveBg.r, rowWrapper.liveBg.g, rowWrapper.liveBg.b, 0.92) }
                                            GradientStop { position: 0.56; color: Qt.rgba(rowWrapper.liveBg.r, rowWrapper.liveBg.g, rowWrapper.liveBg.b, 0.42) }
                                            GradientStop { position: 1.0;  color: Qt.rgba(rowWrapper.liveBg.r, rowWrapper.liveBg.g, rowWrapper.liveBg.b, 0.0) }
                                        }
                                    }
                                }

                                // Pure GPU-scaled left content block (constant font.pixelSize -> silky 144fps, zero CPU glyph jitter!)
                                Column {
                                    anchors.left: parent.left
                                    anchors.leftMargin: 16
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 7
                                    transformOrigin: Item.Left
                                    scale: 0.80 + rowWrapper.focusT * 0.20

                                    Row {
                                        spacing: 8

                                        Rectangle {
                                            visible: rowWrapper.isActive
                                            width: 6
                                            height: 6
                                            radius: 3
                                            color: root._mixColor(Theme.fgMuted, rowWrapper.targetAccent, rowWrapper.focusT)
                                            anchors.verticalCenter: parent.verticalCenter
                                        }

                                        Text {
                                            text: modelData.name
                                            textFormat: Text.PlainText
                                            color: root._mixColor(Theme.fgMuted, rowWrapper.targetFg, rowWrapper.focusT)
                                            font.family: Theme.displayFont
                                            font.pixelSize: Theme.fontSizeLg + 1
                                            font.weight: Font.Bold
                                            anchors.verticalCenter: parent.verticalCenter
                                        }
                                    }

                                    // Calm muted monochrome dots on unselected rows -> bloom to vivid colors ONLY on selected!
                                    Row {
                                        spacing: 6

                                        Repeater {
                                            model: rowWrapper.cardSwatches
                                            delegate: Rectangle {
                                                required property var modelData
                                                readonly property color vividColor: modelData
                                                width: 8
                                                height: 8
                                                radius: 4
                                                color: root._mixColor(Theme.fgDim, vividColor, rowWrapper.focusT)
                                                opacity: 0.55 + rowWrapper.focusT * 0.45
                                            }
                                        }
                                    }
                                }
                            }

                            // Only switch selection on genuine pointer motion in root space
                            // (scrolling/expanding rows under a stationary cursor never change root-space coordinates!)
                            MouseArea {
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onPositionChanged: mouse => {
                                    const pt = mapToItem(root, mouse.x, mouse.y)
                                    if (root._lastMouseX < 0) {
                                        root._lastMouseX = pt.x
                                        root._lastMouseY = pt.y
                                        return
                                    }
                                    const dist = Math.abs(pt.x - root._lastMouseX) + Math.abs(pt.y - root._lastMouseY)
                                    if (dist > 4) {
                                        root._lastMouseX = pt.x
                                        root._lastMouseY = pt.y
                                        root._keyboardMode = false
                                        if (rowWrapper.matchPos >= 0 && root.selectedIndex !== rowWrapper.matchPos) {
                                            root.selectedIndex = rowWrapper.matchPos
                                            root.ensureSelectedVisible(false)
                                        }
                                    }
                                }
                                onClicked: {
                                    if (rowWrapper.matchPos >= 0) {
                                        root.selectedIndex = rowWrapper.matchPos
                                        root.applySelected()
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
