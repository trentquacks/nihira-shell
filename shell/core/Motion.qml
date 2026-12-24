pragma Singleton

import QtQuick
import Quickshell

Singleton {
    id: root

    readonly property bool enabled: Config.motion.enabled
    readonly property real speed: Math.max(0.25, Math.min(3.0, Config.motion.speed || 1.0))

    function ms(baseDuration) {
        if (!enabled) return 0
        return Math.max(16, Math.round(baseDuration / speed))
    }

    readonly property int fast: ms(120)
    readonly property int medium: ms(220)
    readonly property int morph: ms(280)
    readonly property int slow: ms(360)

    readonly property int curveOut: Easing.OutQuint
    readonly property int curveInOut: Easing.InOutCubic
    readonly property int curveExpo: Easing.OutExpo
}
