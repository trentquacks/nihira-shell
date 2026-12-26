pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pipewire
import "../core"

Singleton {
    id: root

    readonly property var defaultSink: Pipewire.defaultAudioSink
    readonly property var defaultSource: Pipewire.defaultAudioSource
    readonly property bool ready: Pipewire.ready && defaultSink !== null && defaultSink !== undefined
    readonly property bool hasMic: Pipewire.ready && defaultSource !== null && defaultSource !== undefined

    readonly property var allNodes: Pipewire.nodes ? Pipewire.nodes.values : []

    function _sortNodes(list) {
        list.sort((a, b) => {
            const la = String(a.nickname || a.description || a.name || "").toLowerCase()
            const lb = String(b.nickname || b.description || b.name || "").toLowerCase()
            if (la !== lb) return la.localeCompare(lb)
            return (a.id || 0) - (b.id || 0)
        })
        return list
    }

    // Output devices (hardware & virtual audio sinks, excluding app streams).
    // Uses PwNode constant properties (isSink, isStream, audio) without gating on n.ready so
    // non-default devices enter sinkTracker immediately and bind reactively on boot & hot-plug.
    readonly property var sinks: {
        const out = []
        for (let i = 0; i < allNodes.length; i++) {
            const n = allNodes[i]
            if (!n || !n.audio) continue
            if (n.isSink && !n.isStream) {
                out.push(n)
            }
        }
        return _sortNodes(out)
    }

    // Input devices (microphones & virtual audio sources, excluding sink monitors & streams)
    readonly property var sources: {
        const out = []
        for (let i = 0; i < allNodes.length; i++) {
            const n = allNodes[i]
            if (!n || !n.audio) continue
            if (!n.isSink && !n.isStream && (n.type & PwNodeType.AudioSource) === PwNodeType.AudioSource) {
                const nm = String(n.name || "")
                if (nm.endsWith(".monitor")) continue
                out.push(n)
            }
        }
        return _sortNodes(out)
    }

    // Active playback streams (per-app audio outputs; AudioOutStream = Audio|Stream|Sink so isSink is true)
    readonly property var streams: {
        const out = []
        for (let i = 0; i < allNodes.length; i++) {
            const n = allNodes[i]
            if (!n || !n.audio) continue
            if (n.isStream && n.isSink && (n.type & PwNodeType.AudioOutStream) === PwNodeType.AudioOutStream) {
                out.push(n)
            }
        }
        return _sortNodes(out)
    }

    // Keep PipeWire audio metadata & volume/mute reactive for all sinks, sources, and playback streams
    PwObjectTracker {
        id: sinkTracker
        objects: {
            const seen = {}
            const list = []
            function pushUnique(n) {
                if (!n) return
                const key = n.id !== undefined ? String(n.id) : ""
                if (key && seen[key]) return
                if (key) seen[key] = true
                list.push(n)
            }
            pushUnique(root.defaultSink)
            pushUnique(root.defaultSource)
            for (let i = 0; i < root.sinks.length; i++) pushUnique(root.sinks[i])
            for (let i = 0; i < root.sources.length; i++) pushUnique(root.sources[i])
            for (let i = 0; i < root.streams.length; i++) pushUnique(root.streams[i])
            return list
        }
    }

    // Real-time 60Hz multi-band FFT audio analyzer (strictly gated for 0% idle CPU)
    readonly property bool peakMonitorActive:
        MediaService.isPlaying && (
            (IslandState.mode === "mediaPlayer" && (Config.media.visualizerStyle || "orbs") !== "off") ||
            (IslandState.mode === "hover" && (Config.media.hoverVisualizer || "waves") !== "off")
        )

    readonly property real orbSensitivity: Math.max(0.10, Math.min(1.0, Config.media.orbSensitivity || 0.38))

    property real bassEnergy: 0.0
    property real midEnergy: 0.0
    property real highEnergy: 0.0
    property real energy: 0.0
    property real stereoBalance: 0.0
    property bool _fftAvailable: true
    property int _fftConsecutiveFails: 0
    property double _fftCooldownUntilMs: 0
    property double _fftStartedAtMs: 0

    // Fired on every real musical note / transient onset:
    // band: 0=bass/kick, 1=mid/piano/melody, 2=high/sparkle
    // strength: 0.35..1.0, pitchNorm: 0..1 (log pitch), balance: -1..1 (L/R stereo)
    signal noteHit(int band, real strength, real pitchNorm, real balance)

    onPeakMonitorActiveChanged: {
        if (peakMonitorActive) {
            // Allow FFT recovery after transient suspend/PipeWire hiccups once cooldown expires
            if (!_fftAvailable && _fftConsecutiveFails < 5 && Date.now() >= _fftCooldownUntilMs) {
                _fftAvailable = true
            }
            if (_fftAvailable) {
                _fftStartedAtMs = Date.now()
                fftProc.command = ["nihira-shell", "audio-fft", "--sensitivity", root.orbSensitivity.toFixed(2)]
                fftProc.running = true
            }
        } else {
            fftProc.running = false
            bassEnergy = 0.0
            midEnergy = 0.0
            highEnergy = 0.0
            energy = 0.0
            stereoBalance = 0.0
            _frameMaxPeak = 0.0
            _avgNorm = 0.0
            _prevNorm = 0.0
        }
    }

    onOrbSensitivityChanged: {
        if (peakMonitorActive && _fftAvailable) {
            fftProc.running = false
            fftProc.command = ["nihira-shell", "audio-fft", "--sensitivity", root.orbSensitivity.toFixed(2)]
            fftProc.running = true
        }
    }

    Process {
        id: fftProc
        running: false

        stdout: SplitParser {
            onRead: data => {
                const line = (data || "").trim()
                if (!line) return
                const parts = line.split(" ")
                if (parts.length < 7) return
                const b = parseFloat(parts[0])
                const m = parseFloat(parts[1])
                const h = parseFloat(parts[2])
                const bal = parseFloat(parts[3])
                const onsetBand = parseInt(parts[4], 10)
                const onsetStr = parseFloat(parts[5])
                const pitch = parseFloat(parts[6])

                if (!isNaN(b)) {
                    root.bassEnergy = b
                    if (root._fftConsecutiveFails > 0 && Date.now() - root._fftStartedAtMs > 3000) {
                        root._fftConsecutiveFails = 0
                    }
                }
                if (!isNaN(m)) root.midEnergy = m
                if (!isNaN(h)) root.highEnergy = h
                if (!isNaN(bal)) root.stereoBalance = bal
                root.energy = Math.max(0, Math.min(1, root.bassEnergy * 0.36 + root.midEnergy * 0.44 + root.highEnergy * 0.20))

                if (!isNaN(onsetBand) && onsetBand >= 0 && !isNaN(onsetStr)) {
                    root.noteHit(onsetBand, onsetStr, isNaN(pitch) ? 0.5 : pitch, root.stereoBalance)
                }
            }
        }

        onExited: (code, status) => {
            if (root.peakMonitorActive && code !== 0) {
                // Fall back to PipeWire peak monitor immediately, then retry FFT after a 15s cooldown
                root._fftConsecutiveFails++
                root._fftCooldownUntilMs = Date.now() + 15000
                root._fftAvailable = false
            }
        }
    }

    // Fallback native PipeWire peak monitor (only used if FFT stream is unavailable)
    PwNodePeakMonitor {
        id: peakMonitor
        node: root.defaultSink
        enabled: root.peakMonitorActive && !root._fftAvailable && root.ready

        onPeakChanged: {
            const p = Math.max(0, Math.min(2.0, peak || 0))
            if (p > root._frameMaxPeak) {
                root._frameMaxPeak = p
            }
        }
    }

    property real _frameMaxPeak: 0.0
    property real _rollingCeiling: 0.08
    property real _avgNorm: 0.0
    property real _prevNorm: 0.0
    property double _lastBeatMs: 0

    Timer {
        id: fallbackTimer
        interval: 25
        repeat: true
        running: peakMonitor.enabled

        onTriggered: {
            const sample = Math.max(peakMonitor.peak || 0, root._frameMaxPeak)
            root._frameMaxPeak = 0.0
            root._rollingCeiling = Math.max(0.03, Math.max(sample, root._rollingCeiling * 0.991))
            const norm = Math.max(0.0, Math.min(1.25, sample / root._rollingCeiling))
            const clamped = Math.min(1.0, norm)
            root.energy = clamped > root.energy ? root.energy * 0.40 + clamped * 0.60 : root.energy * 0.84 + clamped * 0.16
            root.bassEnergy = root.energy
            root.midEnergy = root.energy * 0.92
            root.highEnergy = root.energy * 0.78

            const flux = norm - root._avgNorm
            const rise = norm - root._prevNorm
            const thresh = 0.20 - root.orbSensitivity * 0.13
            const now = Date.now()
            if (sample > 0.006 && now - root._lastBeatMs >= 130 && flux > thresh && rise > 0.015) {
                root._lastBeatMs = now
                root.noteHit(1, Math.max(0.4, Math.min(1.0, clamped)), Math.random(), 0)
            }
            root._avgNorm = root._avgNorm * 0.80 + norm * 0.20
            root._prevNorm = norm
        }
    }

    readonly property real volume: {
        if (!defaultSink || !defaultSink.audio) return 0
        const v = defaultSink.audio.volume
        if (isNaN(v)) return 0
        return Math.max(0, Math.min(1.0, v))
    }

    readonly property bool muted: defaultSink && defaultSink.audio ? !!defaultSink.audio.muted : false
    readonly property string sinkName: nodeLabel(defaultSink) || "Output"

    readonly property real micVolume: {
        if (!defaultSource || !defaultSource.audio) return 0
        const v = defaultSource.audio.volume
        if (isNaN(v)) return 0
        return Math.max(0, Math.min(1.0, v))
    }

    readonly property bool micMuted: defaultSource && defaultSource.audio ? !!defaultSource.audio.muted : false
    readonly property string sourceName: nodeLabel(defaultSource) || "Microphone"

    function nodeLabel(node) {
        if (!node) return ""
        if (node.properties && node.properties["application.name"]) {
            return node.properties["application.name"]
        }
        return node.nickname || node.description || node.name || "Audio"
    }

    function sinkIconFor(node) {
        if (!node) return "volume-high"
        const props = node.properties || ({})
        const hay = (
            String(node.name || "") + " " +
            String(node.description || "") + " " +
            String(node.nickname || "") + " " +
            String(props["device.icon_name"] || "") + " " +
            String(props["device.form-factor"] || "")
        ).toLowerCase()
        if (hay.indexOf("hdmi") >= 0 || hay.indexOf("displayport") >= 0 || hay.indexOf("video-display") >= 0 || hay.indexOf("monitor") >= 0) {
            return "computer"
        }
        if (hay.indexOf("headphone") >= 0 || hay.indexOf("headset") >= 0 || hay.indexOf("bluez") >= 0 || hay.indexOf("bluetooth") >= 0 || hay.indexOf("usb") >= 0) {
            return "headphones"
        }
        return "volume-high"
    }

    function setVolume(v) {
        if (!defaultSink || !defaultSink.audio) return
        const clamped = Math.max(0.0, Math.min(1.0, v))
        defaultSink.audio.volume = clamped
        if (clamped > 0 && defaultSink.audio.muted) {
            defaultSink.audio.muted = false
        }
    }

    function stepVolume(delta) {
        setVolume(volume + delta)
    }

    function toggleMute() {
        if (!defaultSink || !defaultSink.audio) return
        defaultSink.audio.muted = !defaultSink.audio.muted
    }

    function setNodeVolume(node, v) {
        if (!node || !node.ready || !node.audio) return
        node.audio.volume = Math.max(0.0, Math.min(1.0, v))
    }

    function toggleNodeMute(node) {
        if (!node || !node.ready || !node.audio) return
        node.audio.muted = !node.audio.muted
    }

    function setDefaultSink(node) {
        if (!node) return
        Pipewire.preferredDefaultAudioSink = node
    }

    function setMicVolume(v) {
        if (!defaultSource || !defaultSource.audio) return
        const clamped = Math.max(0.0, Math.min(1.0, v))
        defaultSource.audio.volume = clamped
        if (clamped > 0 && defaultSource.audio.muted) {
            defaultSource.audio.muted = false
        }
    }

    function stepMicVolume(delta) {
        setMicVolume(micVolume + delta)
    }

    function toggleMicMute() {
        if (!defaultSource || !defaultSource.audio) return
        defaultSource.audio.muted = !defaultSource.audio.muted
    }

    function setDefaultSource(node) {
        if (!node) return
        Pipewire.preferredDefaultAudioSource = node
    }
}
