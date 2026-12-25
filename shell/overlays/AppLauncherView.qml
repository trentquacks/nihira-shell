import QtQuick
import "../core"
import "../services"
import "../components"

// Apps A — Pure Minimal Speed List App Launcher (440px):
// - Zero tabs, zero breaklines, zero 3px side bars
// - Flat tonal lift + gently dimmed unselected rows matching Theme Picker & Power Menu
// - Parallel height morph when typing so results never chop against the shrinking capsule
Item {
    id: root

    readonly property int layoutWidth: 440
    readonly property bool active: IslandState.mode === "launcher"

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

    readonly property int maxVisibleRows: Math.max(4, Math.min(12, Config.launcher.maxResults || 7))

    readonly property int listContentHeight: {
        if (appResults.length === 0) return 64
        const shown = Math.min(maxVisibleRows, appResults.length)
        return shown * 52 + Math.max(0, shown - 1) * 3 + 14
    }

    readonly property int desiredHeight: 50 + listContentHeight

    width: layoutWidth
    height: desiredHeight
    opacity: 0.0
    visible: active || opacity > 0.01
    state: active ? "active" : ""

    // Tracks islandContainer.height in parallel when filtering live (disabled on open so frame 0 starts at final size)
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

    function _refreshResults() {
        selectedIndex = 0
        appResults = AppSearchService.search(query, 40)
        if (appsListView.count > 0) {
            appsListView.positionViewAtBeginning()
        }
    }

    function moveSelection(delta) {
        const n = appResults.length
        if (n <= 0) return
        _keyboardMode = true
        selectedIndex = (selectedIndex + delta + n) % n
        appsListView.positionViewAtIndex(selectedIndex, ListView.Contain)
    }

    function activateSelected() {
        if (selectedIndex >= 0 && selectedIndex < appResults.length) {
            const chosen = appResults[selectedIndex]
            IslandState.close()
            AppSearchService.launch(chosen)
        }
    }

    onActiveChanged: {
        if (active) {
            _keyboardMode = false
            _lastSceneX = -1
            _lastSceneY = -1
            query = ""
            searchInput.text = ""
            _refreshResults()
            searchInput.forceActiveFocus()
            focusTimer.restart()
        } else {
            // Keep existing results visible during the 85ms exit fade (zero empty flash on close)
            searchInput.focus = false
        }
    }

    Keys.onPressed: event => {
        if (root.active && event.key === Qt.Key_Escape) {
            IslandState.close()
            event.accepted = true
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

        // 1. Clean Borderless Search Header (zero tabs, zero divider line)
        Item {
            width: parent.width
            height: 50

            Row {
                anchors.fill: parent
                anchors.leftMargin: 18
                anchors.rightMargin: 18
                anchors.topMargin: 4
                spacing: 11

                NihiraIcon {
                    anchors.verticalCenter: parent.verticalCenter
                    name: "search"
                    size: 15
                    color: root.query !== "" ? Theme.accent : Theme.fgMuted

                    Behavior on color { ColorAnimation { duration: Motion.fast } }
                }

                Item {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - 26 - (countLabel.visible ? (countLabel.implicitWidth + 11) : 0)
                    height: 30

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.left: parent.left
                        visible: searchInput.text === ""
                        text: "Search apps..."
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
                            root._refreshResults()
                        }

                        Keys.onPressed: event => {
                            if (event.key === Qt.Key_Escape) {
                                if (searchInput.text !== "") {
                                    searchInput.text = ""
                                } else {
                                    IslandState.close()
                                }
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
                            }
                        }
                    }
                }

                Text {
                    id: countLabel
                    visible: root.query !== "" && root.appResults.length > 0
                    anchors.verticalCenter: parent.verticalCenter
                    text: String(root.appResults.length)
                    color: Theme.fgDim
                    font.family: Theme.bodyFont
                    font.pixelSize: Theme.fontSizeXs
                    font.weight: Font.DemiBold
                }
            }
        }

        // 2. Minimal Speed List (flat tonal lift + dimmed neighbors)
        Item {
            width: parent.width
            height: Math.max(0, root.height - 50)
            clip: true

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
                anchors.leftMargin: 10
                anchors.rightMargin: 10
                anchors.topMargin: 4
                anchors.bottomMargin: 10
                spacing: 3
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
                    color: isSel ? Theme.surfaceElevated : "transparent"
                    opacity: isSel ? 1.0 : 0.68

                    Behavior on color { ColorAnimation { duration: Motion.fast; easing.type: Motion.curveOut } }
                    Behavior on opacity { NumberAnimation { duration: Motion.fast; easing.type: Motion.curveOut } }

                    Row {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 12
                        spacing: 12

                        // App icon with clean rounded fallback
                        Rectangle {
                            width: 34
                            height: 34
                            radius: 10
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
                                font.pixelSize: 15
                                font.weight: Font.Bold
                            }
                        }

                        Column {
                            anchors.verticalCenter: parent.verticalCenter
                            width: Math.max(40, parent.width - 34 - 12)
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
    }
}
