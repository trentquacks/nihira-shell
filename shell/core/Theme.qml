pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    // Loaded theme metadata
    property string themeId: "tokyo-night-moon"
    property string themeName: "Tokyo Night Moon"
    property string themeMode: "dark"

    // Base palette colors (default: Tokyo Night Moon)
    property color rawBgSolid: "#07080d"
    property color rawBgGlass: "#0c0f1a"
    property color rawSurface: "#151826"
    property color rawSurfaceElevated: "#1e2236"
    property color rawSurfaceHover: "#292f4a"
    property color rawBorder: "#c8d3f5"

    property color fg: "#e2e8ff"
    property color fgMuted: "#8b95c4"
    property color fgDim: "#58618a"
    property color paletteAccent: "#82aaff"
    property color accentFg: "#0b0d17"

    property color red: "#ff757f"
    property color orange: "#ff966c"
    property color yellow: "#ffc777"
    property color green: "#c3e88d"
    property color cyan: "#86e1fc"
    property color blue: "#82aaff"
    property color purple: "#c099ff"
    property var swatches: ["#ff757f", "#ffc777", "#c3e88d", "#86e1fc", "#82aaff", "#c099ff"]

    // Active computed visual tokens
    readonly property bool isGlass: Config.appearance.surfaceMode === "glass"
    readonly property bool isLight: themeMode === "light"
    readonly property real glassAlpha: Math.max(0.25, Math.min(1.0, Config.appearance.glassOpacity))

    readonly property color bg: isGlass
        ? Qt.rgba(rawBgGlass.r, rawBgGlass.g, rawBgGlass.b, glassAlpha)
        : rawBgSolid

    readonly property color surface: isGlass
        ? Qt.rgba(rawSurface.r, rawSurface.g, rawSurface.b, Math.min(0.88, glassAlpha + 0.06))
        : rawSurface

    readonly property color surfaceElevated: isGlass
        ? Qt.rgba(rawSurfaceElevated.r, rawSurfaceElevated.g, rawSurfaceElevated.b, Math.min(0.92, glassAlpha + 0.10))
        : rawSurfaceElevated

    readonly property color surfaceHover: isGlass
        ? Qt.rgba(rawSurfaceHover.r, rawSurfaceHover.g, rawSurfaceHover.b, Math.min(0.95, glassAlpha + 0.14))
        : rawSurfaceHover

    readonly property color border: Qt.rgba(
        rawBorder.r,
        rawBorder.g,
        rawBorder.b,
        isLight ? 0.16 : (isGlass ? 0.15 : 0.09)
    )

    readonly property color shadowColor: Qt.rgba(0, 0, 0, isLight ? 0.22 : 0.52)

    readonly property color accent: {
        const custom = (Config.appearance.accentOverride || "").trim()
        if (/^#[0-9a-fA-F]{6}$/.test(custom)) return custom
        const extracted = (Config.state.extractedAccent || "").trim()
        if (Config.appearance.accentFromWallpaper && /^#[0-9a-fA-F]{6}$/.test(extracted)) return extracted
        return paletteAccent
    }

    // Typography tokens
    readonly property string displayFont: Config.appearance.displayFont || "SF Pro Rounded"
    readonly property string bodyFont: Config.appearance.bodyFont || "SF Pro Rounded"
    readonly property string monoFont: Config.appearance.monoFont || "JetBrainsMono Nerd Font"
    readonly property string iconFont: "Symbols Nerd Font"

    // Contrast-aware foreground for flat accent fills (white on rich blues/darks, dark on pale pastels)
    readonly property color accentText: {
        const custom = (Config.appearance.accentOverride || "").trim()
        if (/^#[0-9a-fA-F]{6}$/.test(custom) || (Config.appearance.accentFromWallpaper && Config.state.extractedAccent)) {
            const lum = 0.299 * accent.r + 0.587 * accent.g + 0.114 * accent.b
            return lum > 0.62 ? "#0b0d17" : "#ffffff"
        }
        return accentFg
    }

    readonly property int fontSize: Math.max(10, Math.min(22, Config.appearance.fontSize))
    readonly property int fontSizeXs: Math.max(9, fontSize - 3)
    readonly property int fontSizeSm: Math.max(10, fontSize - 2)
    readonly property int fontSizeMd: fontSize
    readonly property int fontSizeLg: fontSize + 4
    readonly property int fontSizeDisplay: fontSize + 10

    // Spacing & Radius scale
    readonly property int space: Math.max(2, Math.min(8, Config.appearance.spacingUnit))
    readonly property int space1: space
    readonly property int space2: space * 2
    readonly property int space3: space * 3
    readonly property int space4: space * 4
    readonly property int space5: space * 5
    readonly property int space6: space * 6

    readonly property int radiusSmall: Math.max(0, Config.appearance.radiusSmall)
    readonly property int radiusMedium: Math.max(0, Config.appearance.radiusMedium)
    readonly property int radiusPill: Math.max(0, Config.appearance.radiusPill)
    readonly property int borderWidth: Math.max(0, Math.min(3, Config.appearance.borderWidth))

    function applyThemeJson(rawText) {
        if (!rawText || rawText.trim() === "") return
        try {
            const parsed = JSON.parse(rawText)
            themeId = parsed.id || Config.appearance.theme
            themeName = parsed.name || themeId
            themeMode = parsed.mode || "dark"
            const c = parsed.colors || {}
            if (c.bgSolid) rawBgSolid = c.bgSolid
            if (c.bgGlass) rawBgGlass = c.bgGlass
            if (c.surface) rawSurface = c.surface
            if (c.surfaceElevated) rawSurfaceElevated = c.surfaceElevated
            if (c.surfaceHover) rawSurfaceHover = c.surfaceHover
            if (c.border) rawBorder = c.border
            if (c.fg) fg = c.fg
            if (c.fgMuted) fgMuted = c.fgMuted
            if (c.fgDim) fgDim = c.fgDim
            if (c.accent) paletteAccent = c.accent
            if (c.accentFg) accentFg = c.accentFg
            if (c.red) red = c.red
            if (c.orange) orange = c.orange
            if (c.yellow) yellow = c.yellow
            if (c.green) green = c.green
            if (c.cyan) cyan = c.cyan
            if (c.blue) blue = c.blue
            if (c.purple) purple = c.purple
            if (Array.isArray(parsed.swatches) && parsed.swatches.length > 0) {
                swatches = parsed.swatches
            }
        } catch (e) {
            console.warn("[nihira-shell] Failed to parse theme JSON:", e)
        }
    }

    function reloadTheme() {
        themeFile.reload()
    }

    // Reactive path binding loads new themes automatically when Config.appearance.theme updates
    // (avoiding premature double-reloads before config.json finishes parsing).
    FileView {
        id: themeFile
        path: Config.themesDir + "/" + (Config.appearance.theme || "tokyo-night-moon") + ".json"
        watchChanges: true
        blockLoading: true

        onLoaded: {
            root.applyThemeJson(this.text())
        }

        onFileChanged: {
            this.reload()
        }

        onLoadFailed: err => {
            console.info("[nihira-shell] Theme file not found, using built-in fallback:", path, err)
        }
    }
}
