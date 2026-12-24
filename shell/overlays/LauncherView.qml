import QtQuick
import Quickshell.Widgets
import "../core"
import "../services"

// Unified Morphing Launcher (Apps + Calculator + Clipboard)
// Fixed final width (464px) centered inside clipped island -> zero mid-morph text bumps.
Item {
    id: root

    readonly property int layoutWidth: 464
    readonly property bool active: IslandState.mode === "launcher"
    readonly property string submode: IslandState.launcherSubmode || "apps"

    property string query: ""
    property int selectedIndex: 0
    property var appResults: []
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
        }
    }

    readonly property int maxVisibleRows: Math.max(4, Math.min(10, Config.launcher.maxResults || 7))

    readonly property int listContentHeight: {
        if (submode === "calc") {
            return CalcService.hasResult ? 96 : 0
        }
        if (submode === "clipboard") {
            const items = ClipboardService.entries
            if (!items || items.length === 0) return 58
            let h = 0
            const shown = Math.min(maxVisibleRows, items.length)
            for (let i = 0; i < shown; i++) {
                h += (items[i].kind === "image" ? 60 : 44) + (i > 0 ? 4 : 0)
            }
            return h + 16
        }
        // Apps mode
        if (appResults.length === 0) return 58
        const shown = Math.min(maxVisibleRows, appResults.length)
        return shown * 52 + Math.max(0, shown - 1) * 4 + 16
    }

    readonly property int desiredHeight: 54 + (listContentHeight > 0 ? (1 + listContentHeight) : 0)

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

    function _refreshCurrentMode() {
        selectedIndex = 0
        if (submode === "apps") {
            appResults = AppSearchService.search(query, 40)
        } else if (submode === "calc") {
            CalcService.evaluate(query)
        } else if (submode === "clipboard") {
            ClipboardService.refresh(query)
        }
    }

    function setSubmode(nextMode) {
        if (IslandState.launcherSubmode === nextMode) return
        IslandState.launcherSubmode = nextMode
        query = ""
        searchInput.text = ""
        _refreshCurrentMode()
        searchInput.forceActiveFocus()
    }

    function cycleSubmode(dir) {
        const order = ["apps", "clipboard", "calc"]
        const idx = order.indexOf(submode)
        const next = order[(idx + dir + order.length) % order.length]
        setSubmode(next)
    }

    function _currentItemCount() {
        if (submode === "apps") return appResults.length
        if (submode === "clipboard") return ClipboardService.entries.length
        return 0
    }

    function moveSelection(delta) {
        const n = _currentItemCount()
        if (n <= 0) return
        _keyboardMode = true
        selectedIndex = (selectedIndex + delta + n) % n
        if (submode === "apps") {
            appsListView.positionViewAtIndex(selectedIndex, ListView.Contain)
        } else if (submode === "clipboard") {
            clipListView.positionViewAtIndex(selectedIndex, ListView.Contain)
        }
    }

    function activateSelected() {
        if (submode === "apps") {
            if (selectedIndex >= 0 && selectedIndex < appResults.length) {
                const chosen = appResults[selectedIndex]
                IslandState.close()
                AppSearchService.launch(chosen)
            }
        } else if (submode === "calc") {
            if (CalcService.hasResult) {
                const val = CalcService.value
                CalcService.copyResult(val)
                IslandState.close()
                IslandState.showOsd("copy", "Copied " + val, -1, 1300)
            }
        } else if (submode === "clipboard") {
            const items = ClipboardService.entries
            if (selectedIndex >= 0 && selectedIndex < items.length) {
                const chosen = items[selectedIndex]
                IslandState.close()
                ClipboardService.selectEntry(chosen)
                IslandState.showOsd("copy", chosen.kind === "image" ? "Copied image" : "Copied to clipboard", -1, 1200)
            }
        }
    }

    function deleteSelectedClip() {
        if (submode !== "clipboard") return
        const items = ClipboardService.entries
        if (selectedIndex >= 0 && selectedIndex < items.length) {
            ClipboardService.deleteEntry(items[selectedIndex])
            if (selectedIndex >= ClipboardService.entries.length && selectedIndex > 0) {
                selectedIndex = ClipboardService.entries.length - 1
            }
        }
    }

    onActiveChanged: {
        if (active) {
            _keyboardMode = false
            _lastSceneX = -1
            _lastSceneY = -1
            query = ""
            searchInput.text = ""
            _refreshCurrentMode()
            focusTimer.restart()
        } else {
            searchInput.focus = false
            CalcService.clear()
        }
    }

    onSubmodeChanged: {
        if (active) {
            _refreshCurrentMode()
            focusTimer.restart()
        }
    }

    Timer {
        id: focusTimer
        interval: 15
        repeat: false
        onTriggered: {
            if (root.active) searchInput.forceActiveFocus()
        }
    }

    Column {
        anchors.fill: parent
        spacing: 0

        // 1. Top Search Bar + Quiet Borderless Mode Tabs
        Item {
            width: parent.width
            height: 54

            Row {
                anchors.fill: parent
                anchors.leftMargin: 18
                anchors.rightMargin: 14
                spacing: 12

                // Mode Glyph
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: {
                        if (root.submode === "calc") return "\uf1ec"
                        if (root.submode === "clipboard") return "\uf0ea"
                        return "\uf002"
                    }
                    color: root.query !== "" ? Theme.accent : Theme.fgMuted
                    font.family: Theme.iconFont
                    font.pixelSize: 15

                    Behavior on color { ColorAnimation { duration: Motion.fast } }
                }

                // Frameless Search Input
                Item {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - 24 - modePills.width - 24
                    height: 30

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.left: parent.left
                        visible: searchInput.text === ""
                        text: {
                            if (root.submode === "calc") return "Calculate or convert..."
                            if (root.submode === "clipboard") return "Search what you copied..."
                            return "Search..."
                        }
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
                            root.query = text
                            root._refreshCurrentMode()
                        }

                        Keys.onPressed: event => {
                            if (event.key === Qt.Key_Escape) {
                                if (searchInput.text !== "") {
                                    searchInput.text = ""
                                } else {
                                    IslandState.close()
                                }
                                event.accepted = true
                            } else if (event.key === Qt.Key_Tab) {
                                root.cycleSubmode(1)
                                event.accepted = true
                            } else if (event.key === Qt.Key_Backtab) {
                                root.cycleSubmode(-1)
                                event.accepted = true
                            } else if (event.key === Qt.Key_Down || (event.key === Qt.Key_N && (event.modifiers & Qt.ControlModifier)) || (event.key === Qt.Key_J && (event.modifiers & Qt.ControlModifier))) {
                                root.moveSelection(1)
                                event.accepted = true
                            } else if (event.key === Qt.Key_Up || (event.key === Qt.Key_P && (event.modifiers & Qt.ControlModifier)) || (event.key === Qt.Key_K && (event.modifiers & Qt.ControlModifier))) {
                                root.moveSelection(-1)
                                event.accepted = true
                            } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                                root.activateSelected()
                                event.accepted = true
                            } else if (root.submode === "clipboard" && (event.key === Qt.Key_Delete || (event.key === Qt.Key_D && (event.modifiers & Qt.ControlModifier)))) {
                                root.deleteSelectedClip()
                                event.accepted = true
                            }
                        }
                    }
                }

                // Quiet Flat Mode Tabs (no borders, subtle tonal active pill)
                Row {
                    id: modePills
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 2

                    Repeater {
                        model: [
                            { id: "apps", label: "Apps" },
                            { id: "clipboard", label: "Clip" },
                            { id: "calc", label: "Calc" }
                        ]

                        delegate: Rectangle {
                            required property var modelData
                            readonly property bool isCur: root.submode === modelData.id

                            height: 24
                            width: tabLbl.implicitWidth + 14
                            radius: 8
                            color: isCur ? Theme.surfaceElevated : (tabHover.hovered ? Theme.surface : "transparent")

                            Behavior on color { ColorAnimation { duration: Motion.fast } }

                            Text {
                                id: tabLbl
                                anchors.centerIn: parent
                                text: modelData.label
                                color: isCur ? Theme.fg : Theme.fgDim
                                font.family: Theme.bodyFont
                                font.pixelSize: Theme.fontSizeXs
                                font.weight: isCur ? Font.DemiBold : Font.Medium
                            }

                            HoverHandler { id: tabHover }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.setSubmode(modelData.id)
                            }
                        }
                    }
                }
            }
        }

        // Hairline divider (hidden when calculator input is empty)
        Rectangle {
            visible: root.listContentHeight > 0
            width: parent.width
            height: 1
            color: Qt.rgba(1, 1, 1, Theme.isLight ? 0.10 : 0.08)
        }

        // 2A. APPS MODE LIST
        Item {
            visible: root.submode === "apps"
            width: parent.width
            height: root.listContentHeight

            Text {
                visible: root.appResults.length === 0
                anchors.centerIn: parent
                text: "No matching applications"
                color: Theme.fgMuted
                font.family: Theme.bodyFont
                font.pixelSize: Theme.fontSizeSm
                font.weight: Font.Medium
            }

            ListView {
                id: appsListView
                visible: root.appResults.length > 0
                anchors.fill: parent
                anchors.margins: 8
                spacing: 4
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                model: root.appResults

                delegate: Rectangle {
                    required property var modelData
                    required property int index
                    readonly property bool isSel: index === root.selectedIndex

                    width: appsListView.width
                    height: 52
                    radius: 14
                    color: isSel ? Theme.surfaceElevated : (appRowHover.hovered ? Theme.surface : "transparent")

                    Behavior on color { ColorAnimation { duration: Motion.fast } }

                    // Crisp left flat accent bar on selected row (matching reference video)
                    Rectangle {
                        visible: isSel
                        width: 3
                        height: 22
                        radius: 1.5
                        color: Theme.accent
                        anchors.left: parent.left
                        anchors.leftMargin: 6
                        anchors.verticalCenter: parent.verticalCenter
                    }

                    Row {
                        anchors.fill: parent
                        anchors.leftMargin: 16
                        anchors.rightMargin: 14
                        spacing: 12

                        // App icon (safe fallback, zero missing-texture checkerboard)
                        Rectangle {
                            width: 32
                            height: 32
                            radius: 9
                            color: appIconImg.visible ? "transparent" : Theme.surfaceHover
                            anchors.verticalCenter: parent.verticalCenter

                            Image {
                                id: appIconImg
                                anchors.fill: parent
                                source: modelData.iconSource
                                fillMode: Image.PreserveAspectFit
                                asynchronous: true
                                smooth: true
                                mipmap: true
                                visible: modelData.iconSource !== "" && status === Image.Ready && implicitWidth > 0
                            }

                            Text {
                                visible: !appIconImg.visible
                                anchors.centerIn: parent
                                text: modelData.initial
                                color: Theme.accent
                                font.family: Theme.displayFont
                                font.pixelSize: 14
                                font.weight: Font.Bold
                            }
                        }

                        Column {
                            anchors.verticalCenter: parent.verticalCenter
                            width: Math.max(40, parent.width - 46)
                            spacing: 1

                            Text {
                                width: parent.width
                                text: modelData.name
                                textFormat: Text.PlainText
                                color: Theme.fg
                                font.family: Theme.bodyFont
                                font.pixelSize: Theme.fontSizeSm + 1
                                font.weight: Font.DemiBold
                                elide: Text.ElideRight
                            }

                            Text {
                                visible: modelData.description !== ""
                                width: parent.width
                                text: modelData.description
                                textFormat: Text.PlainText
                                color: Theme.fgMuted
                                font.family: Theme.bodyFont
                                font.pixelSize: Theme.fontSizeXs
                                font.weight: Font.Medium
                                elide: Text.ElideRight
                            }
                        }
                    }

                    HoverHandler {
                        id: appRowHover
                        onPointChanged: {
                            if (hovered) {
                                root._handlePointerMove(point.scenePosition.x, point.scenePosition.y, index)
                            }
                        }
                    }

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            root.selectedIndex = index
                            root.activateSelected()
                        }
                    }
                }
            }
        }

        // 2B. CALCULATOR MODE CARD
        Item {
            visible: root.submode === "calc" && CalcService.hasResult
            width: parent.width
            height: 96

            Rectangle {
                anchors.fill: parent
                anchors.margins: 10
                radius: 16
                color: calcCardHover.hovered ? Theme.surfaceElevated : Theme.surface

                Behavior on color { ColorAnimation { duration: Motion.fast } }

                Column {
                    anchors.left: parent.left
                    anchors.right: copyHint.left
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.leftMargin: 16
                    anchors.rightMargin: 12
                    spacing: 2

                    Text {
                        width: parent.width
                        text: CalcService.parsed
                        color: Theme.fgMuted
                        font.family: Theme.bodyFont
                        font.pixelSize: Theme.fontSizeXs + 1
                        font.weight: Font.Medium
                        elide: Text.ElideRight
                    }

                    Text {
                        width: parent.width
                        text: CalcService.value
                        color: Theme.fg
                        font.family: Theme.displayFont
                        font.pixelSize: Theme.fontSizeDisplay + 2
                        font.weight: Font.Bold
                        elide: Text.ElideRight
                    }
                }

                Text {
                    id: copyHint
                    anchors.right: parent.right
                    anchors.rightMargin: 16
                    anchors.verticalCenter: parent.verticalCenter
                    text: "↵ Copy"
                    color: Theme.fgDim
                    font.family: Theme.bodyFont
                    font.pixelSize: Theme.fontSizeXs
                    font.weight: Font.Medium
                }

                HoverHandler { id: calcCardHover }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.activateSelected()
                }
            }
        }

        // 2C. CLIPBOARD MODE UNIFIED LIST (text + inline image thumbnails)
        Item {
            visible: root.submode === "clipboard"
            width: parent.width
            height: root.listContentHeight

            Text {
                visible: ClipboardService.entries.length === 0
                anchors.centerIn: parent
                text: ClipboardService.loading ? "Loading clipboard..." : "Clipboard history is empty"
                color: Theme.fgMuted
                font.family: Theme.bodyFont
                font.pixelSize: Theme.fontSizeSm
                font.weight: Font.Medium
            }

            ListView {
                id: clipListView
                visible: ClipboardService.entries.length > 0
                anchors.fill: parent
                anchors.margins: 8
                spacing: 4
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                model: ClipboardService.entries

                delegate: Rectangle {
                    required property var modelData
                    required property int index
                    readonly property bool isSel: index === root.selectedIndex
                    readonly property bool isImg: modelData.kind === "image"

                    width: clipListView.width
                    height: isImg ? 60 : 44
                    radius: 14
                    color: isSel ? Theme.surfaceElevated : (clipRowHover.hovered ? Theme.surface : "transparent")

                    Behavior on color { ColorAnimation { duration: Motion.fast } }

                    // Crisp left accent indicator on selected row
                    Rectangle {
                        visible: isSel
                        width: 3
                        height: isImg ? 26 : 18
                        radius: 1.5
                        color: Theme.accent
                        anchors.left: parent.left
                        anchors.leftMargin: 6
                        anchors.verticalCenter: parent.verticalCenter
                    }

                    Row {
                        anchors.fill: parent
                        anchors.leftMargin: 16
                        anchors.rightMargin: 14
                        spacing: 12

                        // Inline Image Thumbnail (true rounded clip via ClippingRectangle)
                        ClippingRectangle {
                            visible: isImg
                            width: 52
                            height: 38
                            radius: 8
                            color: Theme.surfaceHover
                            anchors.verticalCenter: parent.verticalCenter

                            Image {
                                id: clipThumb
                                anchors.fill: parent
                                source: isImg ? modelData.imagePath : ""
                                fillMode: Image.PreserveAspectCrop
                                asynchronous: true
                                cache: false
                                smooth: true
                                mipmap: true
                                visible: isImg && status === Image.Ready && implicitWidth > 0
                            }

                            Text {
                                visible: !clipThumb.visible
                                anchors.centerIn: parent
                                text: "\uf03e"
                                color: Theme.fgMuted
                                font.family: Theme.iconFont
                                font.pixelSize: 13
                            }
                        }

                        Column {
                            anchors.verticalCenter: parent.verticalCenter
                            width: Math.max(40, parent.width - (isImg ? 66 : 0) - 20)
                            spacing: 2

                            Text {
                                width: parent.width
                                text: modelData.preview
                                textFormat: Text.PlainText
                                color: Theme.fg
                                font.family: Theme.bodyFont
                                font.pixelSize: Theme.fontSizeSm + 1
                                font.weight: isImg ? Font.DemiBold : Font.Medium
                                elide: Text.ElideRight
                            }

                            Text {
                                visible: isImg && modelData.meta !== ""
                                width: parent.width
                                text: modelData.meta
                                textFormat: Text.PlainText
                                color: Theme.fgMuted
                                font.family: Theme.bodyFont
                                font.pixelSize: Theme.fontSizeXs
                                font.weight: Font.Medium
                                elide: Text.ElideRight
                            }
                        }

                        // Quiet delete button on hover
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            visible: clipRowHover.hovered || isSel
                            text: "\uf00d"
                            color: clipDelHover.hovered ? Theme.red : Theme.fgDim
                            font.family: Theme.iconFont
                            font.pixelSize: 11

                            HoverHandler { id: clipDelHover }
                            MouseArea {
                                anchors.fill: parent
                                anchors.margins: -6
                                cursorShape: Qt.PointingHandCursor
                                onClicked: ClipboardService.deleteEntry(modelData)
                            }
                        }
                    }

                    HoverHandler {
                        id: clipRowHover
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
                                ClipboardService.deleteEntry(modelData)
                            } else {
                                root.selectedIndex = index
                                root.activateSelected()
                            }
                        }
                    }
                }
            }
        }
    }
}
