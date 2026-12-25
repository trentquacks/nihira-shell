import QtQuick
import Quickshell.Widgets
import "../core"
import "../services"

// Calm Lower-Horizon osu!-Style Note-Reactive Soft Ambient Orbs:
// Keeps the top half behind album art & track title pure clean dark obsidian, while
// multi-colored soft ambient light orbs bloom and dissolve across the lower horizon
// (underneath controls & scrubber) in sync with vocals, guitars, piano, and beats.
Item {
    id: root

    property bool active: false
    property real intensity: 0.78
    property int cornerRadius: 26
    property bool compactStrip: false

    readonly property bool isRainbow: (Config.media.paletteSource || "album") === "rainbow"
    readonly property var colorPalette: MediaService.visualizerColors

    property var _orbs: []
    property int _colorIdx: 0
    property real _rainbowHue: 204
    property var _recentX: []
    property double _lastFrameMs: 0
    property double _lastSpawnMs: 0
    property real _avgNoteGapMs: 420
    property real _ambientPhase: 0
    property real _smoothEnergy: 0

    readonly property bool needsPaint: visible && width > 10 && height > 10 &&
        ((active && MediaService.isPlaying) || _orbs.length > 0)

    opacity: active ? Math.max(0.2, Math.min(1.0, intensity)) : 0.0
    visible: opacity > 0.005

    Behavior on opacity {
        NumberAnimation { duration: 300; easing.type: Easing.OutCubic }
    }

    function pickNextColor(band) {
        if (isRainbow) {
            const jump = band === 0 ? 44 : (band === 2 ? 72 : 58)
            _rainbowHue = (_rainbowHue + jump + Math.random() * 16) % 360
            return Qt.hsla(_rainbowHue / 360.0, 0.86, 0.56, 1.0)
        }
        const pal = root.colorPalette
        if (!pal || pal.length === 0) {
            const fb = ["#0ea5e9", "#8b5cf6", "#ec4899", "#38bdf8", "#6366f1"]
            const c = Qt.color(fb[_colorIdx % fb.length])
            _colorIdx = (_colorIdx + 1) % fb.length
            return c
        }
        const col = Qt.color(pal[_colorIdx % pal.length])
        _colorIdx = (_colorIdx + 1) % pal.length
        return col
    }

    function spawnNoteOrb(band, strength, pitchNorm, balance) {
        if (!root.active || !MediaService.isPlaying || root.width < 40 || root.height < 40) return

        const cw = orbCanvas.width
        const ch = orbCanvas.height
        const str = Math.max(0.32, Math.min(1.0, strength || 0.55))
        const pitch = Math.max(0.0, Math.min(1.0, isNaN(pitchNorm) ? 0.5 : pitchNorm))
        const bal = Math.max(-1.0, Math.min(1.0, isNaN(balance) ? 0.0 : balance))

        // Horizontal osu!-style spacing across the lower play strip (guided by pitch & balance)
        const minDistX = cw * 0.22
        let cx = cw * (0.12 + pitch * 0.76)

        for (let attempt = 0; attempt < 7; attempt++) {
            const pitchTarget = 0.14 + pitch * 0.72 + bal * 0.08
            const spread = (Math.random() - 0.5) * 0.42
            const tx = Math.max(cw * 0.10, Math.min(cw * 0.90, cw * (pitchTarget + spread)))

            let ok = true
            for (let k = 0; k < _recentX.length; k++) {
                if (Math.abs(tx - _recentX[k]) < minDistX) {
                    ok = false
                    break
                }
            }
            cx = tx
            if (ok) break
        }

        const rxHist = _recentX.slice(-2)
        rxHist.push(cx)
        _recentX = rxHist

        const col = pickNextColor(band)

        // Track musical tempo / note density so orbs linger longer on slow ballads & stay crisp on fast tracks
        const nowMs = Date.now()
        if (_lastSpawnMs > 0) {
            const gap = Math.max(120, Math.min(1800, nowMs - _lastSpawnMs))
            _avgNoteGapMs = _avgNoteGapMs * 0.72 + gap * 0.28
        }
        _lastSpawnMs = nowMs

        const baseDecaySec = Math.max(0.60, Math.min(3.50, Config.media.orbDecay || 1.80))
        // Slow passages (gap > 500ms) linger up to 1.35x; brisk passages (gap < 280ms) trim gently to ~0.78x
        const paceMul = Math.max(0.76, Math.min(1.38, 0.72 + (_avgNoteGapMs / 720.0) * 0.52))
        const baseDecayMs = baseDecaySec * 1000.0 * paceMul

        // Same lush, wide ambient orb scale across both Media Card (444px) and Hover Bar (520px)
        const refW = root.compactStrip ? 444 : cw
        let baseRx = refW * (0.20 + str * 0.09)
        let aspectY = 0.68
        let attackMs = 85
        let decayMs = Math.round(baseDecayMs)
        let peakAlpha = 0.54 + str * 0.22
        let driftY = -(5 + Math.random() * 6)
        let growBoost = 0.36

        if (band === 0) {
            baseRx = refW * (0.26 + str * 0.10)
            aspectY = 0.64
            attackMs = 105
            decayMs = Math.round(baseDecayMs * 1.18)
            peakAlpha = 0.52 + str * 0.20
        } else if (band === 2) {
            baseRx = refW * (0.16 + str * 0.07)
            aspectY = 0.72
            attackMs = 68
            decayMs = Math.round(baseDecayMs * 0.86)
            peakAlpha = 0.56 + str * 0.20
        }

        // Strictly stay in the LOWER region:
        // - Media Card: centers sit along lower edge (0.78..1.10 * ch)
        // - Hover Bar (compactStrip): keep the EXACT same huge ambient orb radii as Media Card,
        //   and tuck centers just below the bottom rim (ch + baseRy * 0.36..0.56) so only the
        //   broad, velvety top horizons rise softly underneath the clock without flooding the bar!
        let cy = ch * (0.86 + Math.random() * 0.20)
        if (root.compactStrip) {
            const baseRy = baseRx * aspectY
            growBoost = 0.24
            driftY = -(4 + Math.random() * 4)
            peakAlpha = Math.min(0.92, peakAlpha + 0.20)
            if (band === 0) {
                cy = ch + baseRy * (0.40 + Math.random() * 0.10)
            } else if (band === 2) {
                cy = ch + baseRy * (0.24 + Math.random() * 0.10)
            } else {
                cy = ch + baseRy * (0.32 + Math.random() * 0.10)
            }
        } else {
            if (band === 0) {
                cy = ch * (0.94 + Math.random() * 0.16)
            } else if (band === 2) {
                cy = ch * (0.78 + Math.random() * 0.18)
            }
        }

        const next = _orbs.slice(-13) // allow up to 14 lingering overlapping orbs
        next.push({
            x: cx,
            y: cy,
            band: band,
            r: Math.round(col.r * 255),
            g: Math.round(col.g * 255),
            b: Math.round(col.b * 255),
            baseRx: baseRx,
            aspectY: aspectY,
            peakAlpha: Math.min(0.92, peakAlpha),
            attackMs: attackMs,
            decayMs: decayMs,
            ageMs: 0,
            driftY: driftY,
            growBoost: growBoost
        })
        _orbs = next
    }

    Connections {
        target: AudioService
        function onNoteHit(band, strength, pitchNorm, balance) {
            root.spawnNoteOrb(band, strength, pitchNorm, balance)
        }
    }

    onActiveChanged: {
        if (active) {
            _lastFrameMs = Date.now()
            orbCanvas.requestPaint()
        }
    }

    onVisibleChanged: {
        if (!visible && !active) {
            _orbs = []
        }
    }

    // 60fps smooth bloom/dissolve engine (0% CPU when closed or paused)
    Timer {
        id: frameTimer
        interval: 16
        repeat: true
        running: root.needsPaint

        onTriggered: {
            const now = Date.now()
            const dt = root._lastFrameMs > 0 ? Math.min(48, Math.max(8, now - root._lastFrameMs)) : 16
            root._lastFrameMs = now
            root._ambientPhase += dt * 0.0010
            root._smoothEnergy = root._smoothEnergy * 0.90 + AudioService.energy * 0.10

            if (root._orbs.length > 0) {
                const alive = []
                for (let i = 0; i < root._orbs.length; i++) {
                    const o = root._orbs[i]
                    // Music-dependent sustain: while the orb's frequency band is actively sustaining,
                    // slow its decay clock slightly so held piano/vocal notes float gracefully longer!
                    let bandHold = 0.0
                    if (MediaService.isPlaying && o.ageMs >= o.attackMs) {
                        if (o.band === 0) bandHold = AudioService.bassEnergy
                        else if (o.band === 1) bandHold = AudioService.midEnergy
                        else bandHold = AudioService.highEnergy
                    }
                    const decayRate = Math.max(0.62, 1.0 - bandHold * 0.36)
                    o.ageMs += (o.ageMs < o.attackMs) ? dt : (dt * decayRate)
                    if (o.ageMs < o.attackMs + o.decayMs) {
                        alive.push(o)
                    }
                }
                root._orbs = alive
            }

            orbCanvas.requestPaint()
        }
    }

    // Hardware rounded-corner clip matching islandContainer radius exactly
    ClippingRectangle {
        anchors.fill: parent
        radius: root.cornerRadius
        color: "transparent"

        Canvas {
            id: orbCanvas
            anchors.fill: parent

            onPaint: {
                const ctx = getContext("2d")
                const w = width
                const h = height
                if (w <= 2 || h <= 2) return

                ctx.clearRect(0, 0, w, h)
                ctx.save()
                ctx.globalCompositeOperation = "screen"

                // Subtle low-slung velvet floor mist right under the scrubber / clock
                if (root.active && MediaService.isPlaying) {
                    const e = root._smoothEnergy
                    const baseA = root.compactStrip
                        ? Math.min(0.36, 0.12 + e * 0.18)
                        : Math.min(0.42, 0.14 + e * 0.22)
                    const pal = root.colorPalette
                    const c0 = root.isRainbow
                        ? Qt.hsla(((root._rainbowHue + root._ambientPhase * 15) % 360) / 360.0, 0.82, 0.52, 1.0)
                        : ((pal && pal.length > 0) ? Qt.color(pal[0]) : Theme.accent)
                    const gx = w * (0.50 + Math.sin(root._ambientPhase * 0.6) * 0.12)
                    const gy = root.compactStrip ? (h * 1.12) : (h * 1.14)
                    const grx = w * (root.compactStrip ? (0.44 + e * 0.08) : (0.46 + e * 0.08))
                    const gry = h * (root.compactStrip ? (0.46 + e * 0.10) : (0.44 + e * 0.10))

                    ctx.save()
                    ctx.translate(gx, gy)
                    ctx.scale(1.0, gry / grx)
                    const bg = ctx.createRadialGradient(0, 0, 0, 0, 0, grx)
                    const r0 = Math.round(c0.r * 255)
                    const g0 = Math.round(c0.g * 255)
                    const b0 = Math.round(c0.b * 255)
                    bg.addColorStop(0.00, "rgba(" + r0 + "," + g0 + "," + b0 + "," + baseA.toFixed(3) + ")")
                    bg.addColorStop(0.45, "rgba(" + r0 + "," + g0 + "," + b0 + "," + (baseA * 0.42).toFixed(3) + ")")
                    bg.addColorStop(1.00, "rgba(" + r0 + "," + g0 + "," + b0 + ",0)")
                    ctx.fillStyle = bg
                    ctx.fillRect(-grx, -grx, grx * 2, grx * 2)
                    ctx.restore()
                }

                // Render active lower-horizon osu!-style note orbs
                const orbs = root._orbs
                for (let i = 0; i < orbs.length; i++) {
                    const o = orbs[i]
                    let alpha = 0
                    let scale = 1.0
                    let yOff = 0

                    if (o.ageMs < o.attackMs) {
                        const p = o.ageMs / o.attackMs
                        const ease = 1.0 - Math.pow(2.0, -6.5 * p)
                        alpha = o.peakAlpha * ease
                        scale = 0.48 + 0.52 * ease
                    } else {
                        // Gentle lingering fade curve (pow 1.55 instead of steep quadratic)
                        const p = Math.min(1.0, (o.ageMs - o.attackMs) / o.decayMs)
                        const inv = 1.0 - p
                        alpha = o.peakAlpha * Math.pow(inv, 1.55)
                        scale = 1.0 + (o.growBoost || 0.36) * (1.0 - inv * inv)
                        yOff = o.driftY * p
                    }

                    if (alpha <= 0.006) continue

                    const radX = Math.max(12, o.baseRx * scale)
                    ctx.save()
                    ctx.translate(o.x, o.y + yOff)
                    ctx.scale(1.0, o.aspectY)

                    const grad = ctx.createRadialGradient(0, 0, 0, 0, 0, radX)
                    grad.addColorStop(0.00, "rgba(" + o.r + "," + o.g + "," + o.b + "," + alpha.toFixed(3) + ")")
                    grad.addColorStop(0.28, "rgba(" + o.r + "," + o.g + "," + o.b + "," + (alpha * 0.62).toFixed(3) + ")")
                    grad.addColorStop(0.58, "rgba(" + o.r + "," + o.g + "," + o.b + "," + (alpha * 0.22).toFixed(3) + ")")
                    grad.addColorStop(0.82, "rgba(" + o.r + "," + o.g + "," + o.b + "," + (alpha * 0.05).toFixed(3) + ")")
                    grad.addColorStop(1.00, "rgba(" + o.r + "," + o.g + "," + o.b + ",0)")

                    ctx.fillStyle = grad
                    ctx.fillRect(-radX, -radX, radX * 2, radX * 2)
                    ctx.restore()
                }

                ctx.restore()
            }
        }
    }
}
