import QtQuick
import QtQuick.Effects
import "../core"

// Crisp bundled SF Symbols Rounded SVG icon with GPU-accelerated theme tinting.
// Rasterizes vector paths at exact physical pixels (size * Screen.devicePixelRatio)
// with mipmap disabled so edges stay razor-sharp at 1x and HiDPI without downscale blur.
Item {
    id: root

    property string name: ""
    property real size: 16
    property color color: Theme.fg

    implicitWidth: Math.round(size)
    implicitHeight: Math.round(size)
    width: implicitWidth
    height: implicitHeight

    Image {
        id: iconSource
        anchors.fill: parent
        visible: false
        asynchronous: false
        cache: true
        smooth: true
        mipmap: false
        fillMode: Image.PreserveAspectFit
        source: root.name !== "" ? Qt.resolvedUrl("../assets/icons/" + root.name + ".svg") : ""
        readonly property real dpr: Math.max(1.0, Screen.devicePixelRatio || 1.0)
        readonly property int rasterPx: Math.max(12, Math.round(root.size * dpr))
        sourceSize: Qt.size(rasterPx, rasterPx)
    }

    MultiEffect {
        anchors.fill: iconSource
        visible: root.name !== "" && iconSource.status === Image.Ready
        source: iconSource
        autoPaddingEnabled: false
        colorization: 1.0
        colorizationColor: Qt.rgba(root.color.r, root.color.g, root.color.b, 1.0)
        opacity: root.color.a
    }
}
