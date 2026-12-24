import QtQuick
import Quickshell.Widgets
import "../core"
import "../services"

// Velvet Rolling Fluid Waves Visualizer:
// Combines the exact infinite-softness Gaussian mist from our velvet radial blooms
// with two genuinely continuous, counter-rolling travelling sine waves along the bottom edge.
// Keeps the upper half behind the clock & track title pure dark while silky colored wave
// crests roll smoothly across the bottom rim and breathe subtly with the music.
Item {
    id: root

    property bool active: false
    property real intensity: 0.78
    property real reachRatio: 0.54
    property int cornerRadius: 24

    readonly property bool shouldAnimate: active && MediaService.isPlaying && visible && width > 10 && height > 10
    readonly property bool isRainbow: (Config.media.paletteSource || "album") === "rainbow"
    readonly property var colorPalette: MediaService.visualizerColors

    property real _time: 0.0
    property real _rainbowDeg: 210.0
    property real _sBass: 0.0
    property real _sMid: 0.0
    property real _sHigh: 0.0

    opacity: (active && MediaService.isPlaying) ? Math.max(0.2, Math.min(1.0, intensity)) : 0.0
    visible: opacity > 0.005

    Behavior on opacity {
        NumberAnimation { duration: 420; easing.type: Easing.OutCubic }
    }

    function pickColor(idx) {
        if (isRainbow) {
            const offsets = [0, 65, 145, 220]
            const h = ((_rainbowDeg + offsets[idx % 4]) % 360) / 360.0
            return Qt.hsla(h, 0.85, 0.55, 1.0)
        }
        const pal = root.colorPalette
        if (!pal || pal.length === 0) {
            const fallback = ["#8b5cf6", "#ec4899", "#3b82f6", "#a855f7"]
            return Qt.color(fallback[idx % 4])
        }
        return Qt.color(pal[idx % pal.length])
    }

    function lerpColorRgb(c1, c2, f) {
        const t = Math.max(0, Math.min(1, f))
        return [
            Math.round((c1.r + (c2.r - c1.r) * t) * 255),
            Math.round((c1.g + (c2.g - c1.g) * t) * 255),
            Math.round((c1.b + (c2.b - c1.b) * t) * 255)
        ]
    }

    // 45fps fluid travelling wave loop (0% CPU when hidden or paused)
    Timer {
        id: animTimer
        interval: 22
        repeat: true
        running: root.shouldAnimate

        onTriggered: {
            // Viscous liquid damping so swells glide gracefully without twitching
            root._sBass = root._sBass * 0.88 + AudioService.bassEnergy * 0.12
            root._sMid = root._sMid * 0.88 + AudioService.midEnergy * 0.12
            root._sHigh = root._sHigh * 0.88 + AudioService.highEnergy * 0.12

            const e = root._sBass * 0.40 + root._sMid * 0.42 + root._sHigh * 0.18
            // Calm, unhurried liquid flow (~0.8..1.2 rad/s — silky slow tide)
            root._time += 0.017 + e * 0.011
            if (root.isRainbow) {
                root._rainbowDeg = (root._rainbowDeg + 0.25) % 360
            }
            waveCanvas.requestPaint()
        }
    }

    onShouldAnimateChanged: {
        if (shouldAnimate) {
            waveCanvas.requestPaint()
        }
    }

    // Hardware rounded-corner clip matching islandContainer radius
    ClippingRectangle {
        anchors.fill: parent
        radius: root.cornerRadius
        color: "transparent"

        Canvas {
            id: waveCanvas
            anchors.fill: parent

            onPaint: {
                const ctx = getContext("2d")
                const w = width
                const h = height
                if (w <= 2 || h <= 2) return

                ctx.clearRect(0, 0, w, h)
                ctx.save()
                ctx.globalCompositeOperation = "screen"

                const bE = Math.min(1.0, root._sBass)
                const mE = Math.min(1.0, root._sMid)
                const hE = Math.min(1.0, root._sHigh)
                const energy = bE * 0.40 + mE * 0.42 + hE * 0.18
                const t = root._time
                const reach = Math.max(0.36, Math.min(0.70, root.reachRatio))

                const col0 = root.pickColor(0)
                const col1 = root.pickColor(1)
                const col2 = root.pickColor(2)

                // Subtle unified liquid under-body along the very bottom rim so wave troughs stay
                // connected as one continuous body of liquid instead of separating into isolated hills.
                const bodyCols = [col0, col1, col2]
                for (let bi = 0; bi < 3; bi++) {
                    const bx = w * (0.18 + bi * 0.32 + Math.sin(t * 0.42 + bi * 2.1) * 0.06)
                    const by = h * 1.18
                    const brx = w * 0.34
                    const bry = h * (reach * 0.62 + energy * 0.08)
                    const bc = bodyCols[bi]
                    const ba = 0.20 + energy * 0.10
                    ctx.save()
                    ctx.translate(bx, by)
                    ctx.scale(1.0, Math.max(0.15, bry / Math.max(1, brx)))
                    const bg = ctx.createRadialGradient(0, 0, 0, 0, 0, brx)
                    const r = Math.round(bc.r * 255)
                    const g = Math.round(bc.g * 255)
                    const b = Math.round(bc.b * 255)
                    bg.addColorStop(0.00, "rgba(" + r + "," + g + "," + b + "," + ba.toFixed(3) + ")")
                    bg.addColorStop(0.55, "rgba(" + r + "," + g + "," + b + "," + (ba * 0.38).toFixed(3) + ")")
                    bg.addColorStop(1.00, "rgba(" + r + "," + g + "," + b + ",0)")
                    ctx.fillStyle = bg
                    ctx.fillRect(-brx, -brx, brx * 2, brx * 2)
                    ctx.restore()
                }

                // Two broad, slow, densely-sampled counter-gliding liquid swells (18 nodes each)
                // so neighboring stamps fuse completely into one seamless liquid surface (zero beads).
                const trains = [
                    {
                        cA: col0,
                        cB: col1,
                        cycles: 0.95,
                        speed: 0.90,
                        phaseOff: 0.0,
                        baseY: h * 1.07 - (bE * 0.5 + energy * 0.5) * h * 0.09,
                        amp: h * (0.12 + energy * 0.10),
                        rx: w * 0.185,
                        ry: h * (reach * 0.72 + bE * 0.09),
                        alpha: 0.145 + energy * 0.075
                    },
                    {
                        cA: col1,
                        cB: col2,
                        cycles: 1.25,
                        speed: -0.72,
                        phaseOff: 2.2,
                        baseY: h * 1.11 - (mE * 0.5 + hE * 0.5) * h * 0.09,
                        amp: h * (0.10 + mE * 0.09),
                        rx: w * 0.175,
                        ry: h * (reach * 0.66 + mE * 0.09),
                        alpha: 0.130 + mE * 0.075
                    }
                ]

                const numNodes = 18
                for (let ti = 0; ti < trains.length; ti++) {
                    const tr = trains[ti]
                    const aspect = Math.max(0.18, tr.ry / Math.max(1, tr.rx))

                    for (let i = 0; i <= numNodes; i++) {
                        const nx = i / numNodes
                        const x = -w * 0.06 + nx * (w * 1.12)

                        // Broad cohesive travelling liquid swell + gentle counter-harmonic
                        const wavePhase = nx * Math.PI * 2.0 * tr.cycles - t * tr.speed + tr.phaseOff
                        const waveH = Math.sin(wavePhase) * 0.76 + Math.cos(wavePhase * 1.45 + t * 0.42) * 0.24
                        const y = tr.baseY - waveH * tr.amp

                        // Smoothly glide the color blend along with the swell
                        const colorMix = 0.5 + 0.5 * Math.sin(nx * Math.PI * 1.2 - t * tr.speed * 0.35 + ti * 1.6)
                        const rgb = root.lerpColorRgb(tr.cA, tr.cB, colorMix)

                        // Subtle crest glow keeps the rolling liquid profile organic & luminous
                        const crestBoost = 0.82 + 0.24 * (waveH * 0.5 + 0.5)
                        const a = Math.min(0.42, tr.alpha * crestBoost)

                        ctx.save()
                        ctx.translate(x, y)
                        ctx.scale(1.0, aspect)

                        const grad = ctx.createRadialGradient(0, 0, 0, 0, 0, tr.rx)
                        grad.addColorStop(0.00, "rgba(" + rgb[0] + "," + rgb[1] + "," + rgb[2] + "," + a.toFixed(3) + ")")
                        grad.addColorStop(0.32, "rgba(" + rgb[0] + "," + rgb[1] + "," + rgb[2] + "," + (a * 0.64).toFixed(3) + ")")
                        grad.addColorStop(0.64, "rgba(" + rgb[0] + "," + rgb[1] + "," + rgb[2] + "," + (a * 0.22).toFixed(3) + ")")
                        grad.addColorStop(1.00, "rgba(" + rgb[0] + "," + rgb[1] + "," + rgb[2] + ",0)")

                        ctx.fillStyle = grad
                        ctx.fillRect(-tr.rx, -tr.rx, tr.rx * 2, tr.rx * 2)
                        ctx.restore()
                    }
                }

                ctx.restore()
            }
        }
    }
}
