pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Mpris
import "../core"

Singleton {
    id: root

    readonly property var playersList: Mpris.players ? Mpris.players.values : []
    // Plain JS ref holder so recording the last-active player never creates a QML binding loop on activePlayer
    readonly property var _sticky: ({ player: null })

    readonly property var activePlayer: {
        if (!playersList || playersList.length === 0) return null
        // 1. Prefer actively playing player first
        for (let i = 0; i < playersList.length; i++) {
            const p = playersList[i]
            if (p && p.playbackState === MprisPlaybackState.Playing) return p
        }
        // 2. Keep sticky last-active player when paused (prevents pausing player B from jumping to paused player A!)
        const sticky = _sticky.player
        if (sticky) {
            for (let i = 0; i < playersList.length; i++) {
                if (playersList[i] === sticky && (sticky.trackTitle || sticky.identity)) {
                    return sticky
                }
            }
        }
        // 3. Next prefer paused player with a title
        for (let i = 0; i < playersList.length; i++) {
            const p = playersList[i]
            if (p && p.playbackState === MprisPlaybackState.Paused && p.trackTitle) return p
        }
        // 4. Fallback to first valid player with metadata
        for (let i = 0; i < playersList.length; i++) {
            const p = playersList[i]
            if (p && (p.trackTitle || p.identity)) return p
        }
        return null
    }

    readonly property bool hasPlayer: activePlayer !== null
    readonly property bool isPlaying: activePlayer !== null && activePlayer.playbackState === MprisPlaybackState.Playing
    readonly property string title: activePlayer ? (activePlayer.trackTitle || activePlayer.identity || "") : ""
    readonly property string artist: activePlayer ? (activePlayer.trackArtist || activePlayer.trackAlbumArtist || "") : ""
    readonly property string artUrl: activePlayer ? (activePlayer.trackArtUrl || "") : ""
    readonly property string identity: activePlayer ? (activePlayer.identity || "") : ""
    readonly property bool canNext: activePlayer ? !!activePlayer.canGoNext : false
    readonly property bool canPrevious: activePlayer ? !!activePlayer.canGoPrevious : false
    readonly property bool canToggle: activePlayer ? !!(activePlayer.canTogglePlaying || activePlayer.canPlay || activePlayer.canPause) : false

    // Live timeline & scrubbing support
    readonly property real length: (activePlayer && activePlayer.lengthSupported && activePlayer.length > 0) ? activePlayer.length : 0
    readonly property bool canSeek: activePlayer ? !!(activePlayer.canSeek && activePlayer.positionSupported && length > 0) : false
    property real position: 0
    readonly property real progress: length > 0 ? Math.max(0, Math.min(1, position / length)) : 0

    // Dynamic visualizer color palette resolved from Config.media.paletteSource
    property var _albumPalette: []
    property var _wallpaperPalette: []
    property string _lastAlbumArt: ""
    property string _lastWpKey: ""

    readonly property string paletteSource: Config.media.paletteSource || "album"

    readonly property string currentWallpaperKey: {
        const map = Config.state.lastWallpapers || ({})
        return (map["_current"] || map[Config.appearance.theme] || "auto") + ":" + Theme.themeMode
    }

    function boostGlow(c) {
        const col = Qt.color(c)
        const h = col.hslHue
        const s = Math.max(0.80, Math.min(0.98, col.hslSaturation * 1.35 + 0.22))
        const l = Math.max(0.48, Math.min(0.60, col.hslLightness * 0.82 + 0.06))
        return Qt.hsla(h < 0 ? 0.58 : h, s, l, 1.0)
    }

    readonly property var visualizerColors: {
        const src = paletteSource
        let raw = []
        if (src === "album" && _albumPalette && _albumPalette.length > 0) {
            raw = _albumPalette
        } else if (src === "wallpaper" && _wallpaperPalette && _wallpaperPalette.length > 0) {
            raw = _wallpaperPalette
        } else if (Theme.swatches && Theme.swatches.length > 0) {
            raw = Theme.swatches
        } else {
            raw = ["#0ea5e9", "#8b5cf6", "#ec4899", "#38bdf8", "#a855f7", "#f472b6"]
        }
        const boosted = []
        for (let i = 0; i < raw.length; i++) {
            boosted.push(boostGlow(raw[i]))
        }
        return boosted
    }

    signal trackChanged(string trackTitle, string trackArtist)

    property string _lastTrackKey: ""
    property bool _trackInitialized: false

    // Wait 50ms after title changes so artist & album art from the same MPRIS PropertiesChanged batch settle
    Timer {
        id: trackChangeDebounce
        interval: 50
        repeat: false
        onTriggered: {
            const key = root.title + "::" + root.artist
            if (root.title !== "" && root._trackInitialized && key !== root._lastTrackKey) {
                root.trackChanged(root.title, root.artist)
            }
            if (root.title !== "") {
                root._lastTrackKey = key
                root._trackInitialized = true
            }
        }
    }

    onTitleChanged: {
        if (title !== "") {
            if (!_trackInitialized) {
                _lastTrackKey = title + "::" + artist
                _trackInitialized = true
            } else {
                trackChangeDebounce.restart()
            }
        }
        syncPosition()
    }

    onActivePlayerChanged: {
        if (activePlayer) _sticky.player = activePlayer
        syncPosition()
    }
    onIsPlayingChanged: {
        if (isPlaying && activePlayer) _sticky.player = activePlayer
        syncPosition()
    }

    onArtUrlChanged: refreshAlbumPalette()
    onCurrentWallpaperKeyChanged: refreshWallpaperPalette()
    onPaletteSourceChanged: {
        refreshAlbumPalette()
        refreshWallpaperPalette()
    }

    Component.onCompleted: {
        refreshAlbumPalette()
        refreshWallpaperPalette()
    }

    Connections {
        target: Config
        function onConfigReloaded() {
            root.refreshAlbumPalette()
            root.refreshWallpaperPalette()
        }
    }

    Connections {
        target: IslandState
        function onModeChanged() {
            if (IslandState.mode === "mediaPlayer" || IslandState.mode === "hover") {
                root.syncPosition()
                root.refreshAlbumPalette()
                root.refreshWallpaperPalette()
            }
        }
    }

    Connections {
        target: root.activePlayer
        function onPositionChanged() {
            root.syncPosition()
        }
    }

    // Poll MPRIS interpolated playback position only while MediaPlayer card is open
    Timer {
        id: positionTimer
        interval: 400
        repeat: true
        running: root.hasPlayer && IslandState.mode === "mediaPlayer"
        onTriggered: root.syncPosition()
    }

    function syncPosition() {
        if (!activePlayer || !activePlayer.positionSupported) {
            position = 0
            return
        }
        const p = activePlayer.position
        if (isNaN(p) || p < 0) {
            position = 0
            return
        }
        position = length > 0 ? Math.min(length, p) : p
    }

    function seekTo(seconds) {
        if (!activePlayer || !canSeek) return
        const clamped = Math.max(0, Math.min(length, seconds))
        activePlayer.position = clamped
        position = clamped
    }

    function seekBy(deltaSeconds) {
        if (!activePlayer || !canSeek) return
        seekTo(position + deltaSeconds)
    }

    function formatTime(sec) {
        if (isNaN(sec) || sec <= 0) return "00:00"
        const total = Math.floor(sec)
        const h = Math.floor(total / 3600)
        const m = Math.floor((total % 3600) / 60)
        const s = total % 60
        const mm = m < 10 ? ("0" + m) : ("" + m)
        const ss = s < 10 ? ("0" + s) : ("" + s)
        return h > 0 ? (h + ":" + mm + ":" + ss) : (mm + ":" + ss)
    }

    function refreshAlbumPalette() {
        const src = Config.media.paletteSource || "album"
        if (src !== "album") return
        if (!artUrl || artUrl === "") {
            _albumPalette = []
            _lastAlbumArt = ""
            return
        }
        if (artUrl === _lastAlbumArt && _albumPalette.length > 0) return
        _lastAlbumArt = artUrl
        albumPaletteProc.running = false
        albumPaletteProc.command = ["nihira-shell", "theme", "extract-palette", artUrl, "6", "--vibrant"]
        albumPaletteProc.running = true
    }

    function refreshWallpaperPalette() {
        const src = Config.media.paletteSource || "album"
        if (src !== "wallpaper") return
        if (currentWallpaperKey === _lastWpKey && _wallpaperPalette.length > 0) return
        _lastWpKey = currentWallpaperKey
        wpPaletteProc.running = false
        wpPaletteProc.command = ["nihira-shell", "theme", "extract-palette", "wallpaper", "6", "--vibrant"]
        wpPaletteProc.running = true
    }

    Process {
        id: albumPaletteProc
        stdout: StdioCollector {
            onStreamFinished: {
                const raw = (text || "").trim()
                if (!raw) return
                try {
                    const parsed = JSON.parse(raw)
                    if (Array.isArray(parsed) && parsed.length > 0) {
                        root._albumPalette = parsed
                    }
                } catch (e) {
                    console.warn("[nihira-shell] Failed to parse album palette:", e)
                }
            }
        }
    }

    Process {
        id: wpPaletteProc
        stdout: StdioCollector {
            onStreamFinished: {
                const raw = (text || "").trim()
                if (!raw) return
                try {
                    const parsed = JSON.parse(raw)
                    if (Array.isArray(parsed) && parsed.length > 0) {
                        root._wallpaperPalette = parsed
                    }
                } catch (e) {
                    console.warn("[nihira-shell] Failed to parse wallpaper palette:", e)
                }
            }
        }
    }

    function togglePlaying() {
        if (!activePlayer) return
        if (activePlayer.canTogglePlaying) {
            activePlayer.togglePlaying()
        } else if (isPlaying && activePlayer.canPause) {
            activePlayer.pause()
        } else if (activePlayer.canPlay) {
            activePlayer.play()
        }
    }

    function next() {
        if (activePlayer && activePlayer.canGoNext) {
            activePlayer.next()
        }
    }

    function previous() {
        if (activePlayer && activePlayer.canGoPrevious) {
            activePlayer.previous()
        }
    }
}
