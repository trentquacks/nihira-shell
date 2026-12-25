import QtQuick
import Quickshell.Widgets
import "../core"
import "../services"
import "../components"

// Direction A — Split-Preview Clipboard History (580px):
// - Zero tabs, zero breaklines, pure flat tonal hierarchy
// - Left pane (230px): compact scannable list (persistent Flickable + Repeater -> zero Qt 6.12 incubator crash risk)
// - Right pane (316px): live crisp screenshot preview or scrollable multi-line wrapped text/code
// - Built-in wl-clipboard store: instant synchronous JS filtering, Pin (Alt+P), 2-step Clear All (Ctrl+Shift+Del)
Item {
    id: root

    readonly property int layoutWidth: 580
    readonly property bool active: IslandState.mode === "clipboard"

    property string query: ""
    property int selectedIndex: 0
    property bool confirmClear: false
    property bool _keyboardMode: false
    property real _lastSceneX: -1
    property real _lastSceneY: -1

    readonly property var entries: ClipboardService.entries || []
    readonly property var selectedEntry: (selectedIndex >= 0 && selectedIndex < entries.length)
        ? entries[selectedIndex]
        : null

    readonly property int bodyHeight: entries.length > 0 ? 296 : 84
    readonly property int desiredHeight: 50 + bodyHeight

    width: layoutWidth
    height: desiredHeight
    opacity: 0.0
    visible: active || opacity > 0.01
    state: active ? "active" : ""

    // Parallel height morph when filtering/deleting between populated and empty states
    Behavior on height {
        enabled: root.active && root.opacity > 0.5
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
        }
    }

    function ensureSelectedVisible(instant) {
        const n = entries.length
        if (n <= 0 || clipFlickable.height <= 0) return
        const idx = Math.max(0, Math.min(n - 1, selectedIndex))
        const rowH = 46
        const rowStride = 50
        const selTop = idx * rowStride
        const selBottom = selTop + rowH
        const totalH = n * rowH + Math.max(0, n - 1) * 4
        const maxY = Math.max(0, totalH - clipFlickable.height)

        let targetY = clipFlickable.contentY
        if (selTop < targetY) {
            targetY = selTop
        } else if (selBottom > targetY + clipFlickable.height) {
            targetY = selBottom - clipFlickable.height
        }
        targetY = Math.max(0, Math.min(maxY, targetY))

        listScrollAnim.stop()
        if (instant) {
            clipFlickable.contentY = targetY
        } else if (Math.abs(targetY - clipFlickable.contentY) > 0.5) {
            listScrollAnim.from = clipFlickable.contentY
            listScrollAnim.to = targetY
            listScrollAnim.restart()
        }
    }

    function moveSelection(delta) {
        const n = entries.length
        if (n <= 0) return
        _keyboardMode = true
        selectedIndex = (selectedIndex + delta + n) % n
        ensureSelectedVisible(false)
    }

    function activateSelected() {
        const chosen = selectedEntry
        if (!chosen) return
        IslandState.close()
        ClipboardService.selectEntry(chosen)
        IslandState.showOsd("copy", chosen.kind === "image" ? "Copied image" : "Copied to clipboard", -1, 1200)
    }

    function deleteAt(idx) {
        if (idx < 0 || idx >= entries.length) return
        const target = entries[idx]
        ClipboardService.deleteEntry(target)
        const nextLen = ClipboardService.entries.length
        if (nextLen <= 0) {
            selectedIndex = 0
        } else if (selectedIndex >= nextLen) {
            selectedIndex = nextLen - 1
            ensureSelectedVisible(false)
        }
    }

    function togglePinAt(idx) {
        if (idx < 0 || idx >= entries.length) return
        const target = entries[idx]
        const targetId = target.id
        ClipboardService.togglePin(target)
        const updated = ClipboardService.entries || []
        for (let i = 0; i < updated.length; i++) {
            if (updated[i] && updated[i].id === targetId) {
                selectedIndex = i
                ensureSelectedVisible(false)
                break
            }
        }
    }

    function requestClearAll() {
        if (ClipboardService.unpinnedCount <= 0) return
        if (!confirmClear) {
            confirmClear = true
            clearConfirmTimer.restart()
            return
        }
        clearConfirmTimer.stop()
        confirmClear = false
        ClipboardService.clearUnpinned()
        selectedIndex = 0
        clipFlickable.contentY = 0
    }

    onSelectedEntryChanged: {
        previewFlickable.contentY = 0
    }

    onEntriesChanged: {
        if (entries.length === 0) {
            selectedIndex = 0
        } else if (selectedIndex >= entries.length) {
            selectedIndex = entries.length - 1
        }
    }

    onActiveChanged: {
        if (active) {
            _keyboardMode = false
            _lastSceneX = -1
            _lastSceneY = -1
            confirmClear = false
            clearConfirmTimer.stop()
            query = ""
            searchInput.text = ""
            selectedIndex = 0
            clipFlickable.contentY = 0
            previewFlickable.contentY = 0
            ClipboardService.setQuery("")
            searchInput.forceActiveFocus()
            focusTimer.restart()
        } else {
            // Preserve current entries & scroll during 85ms exit fade
            confirmClear = false
            clearConfirmTimer.stop()
            listScrollAnim.stop()
            searchInput.focus = false
        }
    }

    Keys.onPressed: event => {
        if (root.active && event.key === Qt.Key_Escape) {
            if (root.confirmClear) {
                root.confirmClear = false
                clearConfirmTimer.stop()
            } else {
                IslandState.close()
            }
            event.accepted = true
        }
    }

    Timer {
        id: clearConfirmTimer
        interval: 2500
        repeat: false
        onTriggered: root.confirmClear = false
    }

    Timer {
        id: focusTimer
        interval: 15
        repeat: false
        onTriggered: {
            if (root.active) searchInput.forceActiveFocus()
        }
    }

    NumberAnimation {
        id: listScrollAnim
        target: clipFlickable
        property: "contentY"
        duration: Motion.fast
        easing.type: Motion.curveOut
    }

    Column {
        anchors.fill: parent
        spacing: 0

        // 1. Clean Borderless Search Header (zero tabs, zero divider line)
        Item {
            width: parent.width
            height: 50

            Row {
                anchors.fill: parent
                anchors.leftMargin: 18
                anchors.rightMargin: 16
                anchors.topMargin: 4
                spacing: 10

                NihiraIcon {
                    anchors.verticalCenter: parent.verticalCenter
                    name: "clipboard"
                    size: 15
                    color: root.query !== "" ? Theme.accent : Theme.fgMuted

                    Behavior on color { ColorAnimation { duration: Motion.fast } }
                }

                Item {
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.max(80, parent.width - 15 - 10 - rightHeaderRow.implicitWidth - (rightHeaderRow.visible ? 10 : 0))
                    height: 30

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.left: parent.left
                        visible: searchInput.text === ""
                        text: "Search clipboard..."
                        color: Theme.fgDim
                        font.family: Theme.bodyFont
                        font.pixelSize: Theme.fontSizeMd
                        font.weight: Font.Medium
                    }

                    TextInput {
                        id: searchInput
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
                            if (!root.active) return
                            root.query = text
                            root.selectedIndex = 0
                            clipFlickable.contentY = 0
                            ClipboardService.setQuery(text)
                        }

                        Keys.onPressed: event => {
                            const ctrl = (event.modifiers & Qt.ControlModifier) !== 0
                            const shift = (event.modifiers & Qt.ShiftModifier) !== 0
                            const alt = (event.modifiers & Qt.AltModifier) !== 0

                            if (event.key === Qt.Key_Escape) {
                                if (root.confirmClear) {
                                    root.confirmClear = false
                                    clearConfirmTimer.stop()
                                } else if (searchInput.text !== "") {
                                    searchInput.text = ""
                                } else {
                                    IslandState.close()
                                }
                                event.accepted = true
                            } else if (ctrl && shift && (event.key === Qt.Key_Delete || event.key === Qt.Key_Backspace)) {
                                root.requestClearAll()
                                event.accepted = true
                            } else if (alt && event.key === Qt.Key_P) {
                                root.togglePinAt(root.selectedIndex)
                                event.accepted = true
                            } else if (event.key === Qt.Key_Down || (event.key === Qt.Key_N && ctrl) || (event.key === Qt.Key_J && ctrl)) {
                                root.moveSelection(1)
                                event.accepted = true
                            } else if (event.key === Qt.Key_Up || (event.key === Qt.Key_P && ctrl) || (event.key === Qt.Key_K && ctrl)) {
                                root.moveSelection(-1)
                                event.accepted = true
                            } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                                root.activateSelected()
                                event.accepted = true
                            } else if (event.key === Qt.Key_Delete || (event.key === Qt.Key_D && ctrl)) {
                                root.deleteAt(root.selectedIndex)
                                event.accepted = true
                            }
                        }
                    }
                }

                Row {
                    id: rightHeaderRow
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 8
                    visible: root.entries.length > 0 || ClipboardService.unpinnedCount > 0

                    Text {
                        id: metaCount
                        anchors.verticalCenter: parent.verticalCenter
                        visible: root.entries.length > 0
                        text: root.entries.length + (root.entries.length === 1 ? " item" : " items")
                        color: Theme.fgDim
                        font.family: Theme.bodyFont
                        font.pixelSize: Theme.fontSizeXs
                        font.weight: Font.DemiBold
                    }

                    Rectangle {
                        id: clearBtn
                        anchors.verticalCenter: parent.verticalCenter
                        visible: ClipboardService.unpinnedCount > 0
                        width: clearLabel.implicitWidth + 14
                        height: 22
                        radius: 8
                        color: root.confirmClear
                            ? Qt.rgba(Theme.red.r, Theme.red.g, Theme.red.b, 0.22)
                            : (clearHover.hovered ? Theme.surfaceElevated : "transparent")

                        Behavior on color { ColorAnimation { duration: Motion.fast } }

                        Text {
                            id: clearLabel
                            anchors.centerIn: parent
                            text: root.confirmClear ? "Clear?" : "Clear"
                            color: root.confirmClear
                                ? Theme.red
                                : (clearHover.hovered ? Theme.fg : Theme.fgDim)
                            font.family: Theme.bodyFont
                            font.pixelSize: Theme.fontSizeXs
                            font.weight: Font.DemiBold

                            Behavior on color { ColorAnimation { duration: Motion.fast } }
                        }

                        HoverHandler { id: clearHover }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.requestClearAll()
                        }
                    }
                }
            }
        }

        // 2. Split Body (Left compact list + Right live preview pane)
        Item {
            width: parent.width
            height: Math.max(0, root.height - 50)
            clip: true

            // Empty / Loading state
            Text {
                visible: root.entries.length === 0
                anchors.centerIn: parent
                text: ClipboardService.loading
                    ? "Loading clipboard..."
                    : (root.query !== "" ? "No matching clipboard entries" : "Clipboard history is empty")
                color: Theme.fgMuted
                font.family: Theme.bodyFont
                font.pixelSize: Theme.fontSizeSm
                font.weight: Font.Medium
            }

            // Populated Split Container
            Item {
                visible: root.entries.length > 0
                anchors.fill: parent
                anchors.leftMargin: 12
                anchors.rightMargin: 12
                anchors.topMargin: 4
                anchors.bottomMargin: 12

                // 2A. Left Pane: Compact Scannable List (230px)
                Flickable {
                    id: clipFlickable
                    anchors.left: parent.left
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    width: 230
                    contentWidth: width
                    contentHeight: clipCol.implicitHeight
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds

                    onMovementStarted: listScrollAnim.stop()

                    Column {
                        id: clipCol
                        width: clipFlickable.width
                        spacing: 4

                        Repeater {
                            model: root.entries

                            delegate: Rectangle {
                                id: clipRow
                                required property var modelData
                                required property int index
                                readonly property bool isSel: index === root.selectedIndex
                                readonly property bool isImg: modelData.kind === "image"
                                readonly property bool isPinned: !!modelData.pinned

                                width: clipCol.width
                                height: 46
                                radius: 13
                                color: isSel ? Theme.surfaceElevated : "transparent"
                                opacity: isSel ? 1.0 : 0.68

                                Behavior on color { ColorAnimation { duration: Motion.fast; easing.type: Motion.curveOut } }
                                Behavior on opacity { NumberAnimation { duration: Motion.fast; easing.type: Motion.curveOut } }

                                HoverHandler {
                                    id: rowHover
                                    onPointChanged: {
                                        if (hovered) {
                                            root._handlePointerMove(point.scenePosition.x, point.scenePosition.y, index)
                                        }
                                    }
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: mouse => {
                                        if (mouse.button === Qt.RightButton) {
                                            root.deleteAt(index)
                                        } else {
                                            root.selectedIndex = index
                                            root.activateSelected()
                                        }
                                    }
                                }

                                Row {
                                    anchors.fill: parent
                                    anchors.leftMargin: 10
                                    anchors.rightMargin: 10
                                    spacing: 10

                                    // 28x28 rounded mini thumbnail or type badge
                                    ClippingRectangle {
                                        width: 28
                                        height: 28
                                        radius: 8
                                        color: Theme.surface
                                        anchors.verticalCenter: parent.verticalCenter

                                        Image {
                                            id: miniThumb
                                            anchors.fill: parent
                                            source: clipRow.isImg ? (modelData.imagePath || "") : ""
                                            fillMode: Image.PreserveAspectCrop
                                            sourceSize.width: 96
                                            asynchronous: true
                                            cache: true
                                            smooth: true
                                            mipmap: true
                                            visible: clipRow.isImg && status === Image.Ready && implicitWidth > 0
                                        }

                                        NihiraIcon {
                                            anchors.centerIn: parent
                                            visible: !miniThumb.visible && (clipRow.isImg || modelData.isUrl)
                                            name: clipRow.isImg ? "image" : "link"
                                            size: 13
                                            color: clipRow.isSel ? Theme.accent : Theme.fgMuted

                                            Behavior on color { ColorAnimation { duration: Motion.fast } }
                                        }

                                        Text {
                                            anchors.centerIn: parent
                                            visible: !miniThumb.visible && !clipRow.isImg && !modelData.isUrl
                                            text: modelData.isCode ? "{}" : "Aa"
                                            color: clipRow.isSel ? Theme.accent : Theme.fgMuted
                                            font.family: modelData.isCode ? Theme.monoFont : Theme.bodyFont
                                            font.pixelSize: 10
                                            font.weight: Font.Bold

                                            Behavior on color { ColorAnimation { duration: Motion.fast } }
                                        }
                                    }

                                    Column {
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: Math.max(30, parent.width - 28 - 10 - (clipRow.isPinned ? 18 : 0))
                                        spacing: 1

                                        Text {
                                            width: parent.width
                                            text: clipRow.isImg ? "Screenshot" : (modelData.preview || "")
                                            textFormat: Text.PlainText
                                            color: Theme.fg
                                            font.family: Theme.bodyFont
                                            font.pixelSize: Theme.fontSizeSm
                                            font.weight: Font.DemiBold
                                            elide: Text.ElideRight
                                        }

                                        Text {
                                            width: parent.width
                                            text: modelData.meta || (clipRow.isImg ? "Image" : "Text")
                                            textFormat: Text.PlainText
                                            color: Theme.fgMuted
                                            font.family: Theme.bodyFont
                                            font.pixelSize: Theme.fontSizeXs - 1
                                            font.weight: Font.Medium
                                            elide: Text.ElideRight
                                        }
                                    }

                                    NihiraIcon {
                                        anchors.verticalCenter: parent.verticalCenter
                                        visible: clipRow.isPinned
                                        name: "pin"
                                        size: 11
                                        color: Theme.accent
                                    }
                                }
                            }
                        }
                    }
                }

                // 2B. Right Pane: Spacious Borderless Live Preview Card (316px)
                Rectangle {
                    id: previewCard
                    anchors.left: clipFlickable.right
                    anchors.leftMargin: 10
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    radius: 16
                    color: Theme.surface
                    clip: true

                    readonly property bool isImg: !!(root.selectedEntry && root.selectedEntry.kind === "image")
                    readonly property bool isCode: !!(root.selectedEntry && root.selectedEntry.isCode)
                    readonly property bool isPinned: !!(root.selectedEntry && root.selectedEntry.pinned)

                    // Live Preview Stage
                    Item {
                        id: previewStage
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.bottom: previewFooter.top
                        anchors.leftMargin: 14
                        anchors.rightMargin: 14
                        anchors.topMargin: 14
                        anchors.bottomMargin: 10

                        // Image Preview (aspect-fitted with crisp rounded corners & zero edge cropping)
                        Item {
                            anchors.fill: parent
                            visible: previewCard.isImg

                            readonly property real iw: bigPreviewImg.implicitWidth
                            readonly property real ih: bigPreviewImg.implicitHeight
                            readonly property real scaleFit: (iw > 0 && ih > 0)
                                ? Math.min(2.0, width / iw, height / ih)
                                : 1.0
                            readonly property real fitW: (iw > 0 && ih > 0)
                                ? Math.min(width, Math.max(48, Math.round(iw * scaleFit)))
                                : width
                            readonly property real fitH: (iw > 0 && ih > 0)
                                ? Math.min(height, Math.max(48, Math.round(ih * scaleFit)))
                                : height

                            ClippingRectangle {
                                anchors.centerIn: parent
                                width: parent.fitW
                                height: parent.fitH
                                radius: 11
                                color: Theme.surfaceElevated

                                Image {
                                    id: bigPreviewImg
                                    anchors.fill: parent
                                    source: previewCard.isImg ? (root.selectedEntry.imagePath || "") : ""
                                    fillMode: Image.PreserveAspectFit
                                    asynchronous: true
                                    cache: true
                                    smooth: true
                                    mipmap: true
                                    opacity: status === Image.Ready ? 1.0 : 0.0

                                    Behavior on opacity {
                                        NumberAnimation { duration: Motion.ms(90); easing.type: Easing.OutCubic }
                                    }
                                }

                                NihiraIcon {
                                    anchors.centerIn: parent
                                    visible: bigPreviewImg.status !== Image.Ready
                                    name: "image"
                                    size: 24
                                    color: Theme.fgDim
                                }
                            }
                        }

                        // Multi-line Text / Code Preview (scrollable for long snippets)
                        Flickable {
                            id: previewFlickable
                            anchors.fill: parent
                            visible: !previewCard.isImg && root.selectedEntry !== null
                            contentWidth: width
                            contentHeight: previewText.implicitHeight
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds

                            Text {
                                id: previewText
                                width: previewFlickable.width
                                text: root.selectedEntry
                                    ? (root.selectedEntry.content || root.selectedEntry.preview || "")
                                    : ""
                                textFormat: Text.PlainText
                                color: Theme.fg
                                font.family: previewCard.isCode ? Theme.monoFont : Theme.bodyFont
                                font.pixelSize: previewCard.isCode ? 11.5 : 13
                                font.weight: previewCard.isCode ? Font.Normal : Font.Medium
                                lineHeight: 1.48
                                wrapMode: Text.Wrap
                            }
                        }
                    }

                    // Quiet Footer Row: metadata left + borderless pin & delete buttons right
                    Item {
                        id: previewFooter
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        anchors.leftMargin: 14
                        anchors.rightMargin: 10
                        anchors.bottomMargin: 10
                        height: 24

                        Text {
                            anchors.left: parent.left
                            anchors.right: pinBtn.left
                            anchors.rightMargin: 8
                            anchors.verticalCenter: parent.verticalCenter
                            text: root.selectedEntry ? (root.selectedEntry.meta || "") : ""
                            textFormat: Text.PlainText
                            color: Theme.fgDim
                            font.family: Theme.bodyFont
                            font.pixelSize: Theme.fontSizeXs
                            font.weight: Font.DemiBold
                            elide: Text.ElideRight
                        }

                        Rectangle {
                            id: pinBtn
                            anchors.right: deleteBtn.left
                            anchors.rightMargin: 4
                            anchors.verticalCenter: parent.verticalCenter
                            width: 24
                            height: 24
                            radius: 8
                            color: previewCard.isPinned
                                ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, pinBtnHover.hovered ? 0.24 : 0.16)
                                : (pinBtnHover.hovered ? Theme.surfaceElevated : "transparent")

                            Behavior on color { ColorAnimation { duration: Motion.fast } }

                            NihiraIcon {
                                anchors.centerIn: parent
                                name: "pin"
                                size: 12
                                color: previewCard.isPinned
                                    ? Theme.accent
                                    : (pinBtnHover.hovered ? Theme.fg : Theme.fgDim)

                                Behavior on color { ColorAnimation { duration: Motion.fast } }
                            }

                            HoverHandler { id: pinBtnHover }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.togglePinAt(root.selectedIndex)
                            }
                        }

                        Rectangle {
                            id: deleteBtn
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            width: 24
                            height: 24
                            radius: 8
                            color: delBtnHover.hovered
                                ? Qt.rgba(Theme.red.r, Theme.red.g, Theme.red.b, 0.16)
                                : "transparent"

                            Behavior on color { ColorAnimation { duration: Motion.fast } }

                            NihiraIcon {
                                anchors.centerIn: parent
                                name: "trash"
                                size: 13
                                color: delBtnHover.hovered ? Theme.red : Theme.fgDim

                                Behavior on color { ColorAnimation { duration: Motion.fast } }
                            }

                            HoverHandler { id: delBtnHover }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.deleteAt(root.selectedIndex)
                            }
                        }
                    }
                }
            }
        }
    }
}
