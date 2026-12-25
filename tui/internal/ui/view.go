package ui

import (
	"fmt"
	"math"
	"strings"

	"github.com/charmbracelet/lipgloss"

	"github.com/wuki/nihira-shell/tui/internal/doctor"
)

type viewPalette struct {
	accent   lipgloss.Color
	accentFg lipgloss.Color
	fg       lipgloss.Color
	muted    lipgloss.Color
	dim      lipgloss.Color
	surf     lipgloss.Color
	elev     lipgloss.Color
	green    lipgloss.Color
	yellow   lipgloss.Color
	red      lipgloss.Color
}

func (m Model) activePalette() viewPalette {
	c := m.activeTheme.Colors
	accent := lipgloss.Color(c.Accent)
	if m.cfg.Appearance.AccentFromWallpaper && strings.HasPrefix(m.extractedAccent, "#") && len(m.extractedAccent) == 7 {
		accent = lipgloss.Color(m.extractedAccent)
	}
	if strings.HasPrefix(m.cfg.Appearance.AccentOverride, "#") && len(m.cfg.Appearance.AccentOverride) == 7 {
		accent = lipgloss.Color(m.cfg.Appearance.AccentOverride)
	}
	return viewPalette{
		accent:   accent,
		accentFg: lipgloss.Color(c.AccentFg),
		fg:       lipgloss.Color(c.Fg),
		muted:    lipgloss.Color(c.FgMuted),
		dim:      lipgloss.Color(c.FgDim),
		surf:     lipgloss.Color(c.Surface),
		elev:     lipgloss.Color(c.SurfaceElevated),
		green:    lipgloss.Color(c.Green),
		yellow:   lipgloss.Color(c.Yellow),
		red:      lipgloss.Color(c.Red),
	}
}

func (m Model) View() string {
	p := m.activePalette()
	totalW := max(72, m.width-2)
	sidebarW := 24
	if totalW < 82 {
		sidebarW = 22
	}
	contentW := max(44, totalW-sidebarW-4)

	headerBox := m.renderHeader(totalW, p)
	footer := m.renderFooter(totalW, p)

	// Fit strictly within terminal height so the top header bar is never scrolled off-screen
	headerH := lipgloss.Height(headerBox)
	footerH := lipgloss.Height(footer)
	availOuterH := max(12, m.height-headerH-footerH)
	paneH := max(10, availOuterH-2) // subtract top+bottom rounded border rows
	// Inside contentBox: Padding(1,1) = 2 rows, title + divider = 2 rows
	maxBodyLines := max(5, paneH-4)

	sidebarBox := m.renderSidebar(sidebarW, paneH, p)

	var bodyLines []string
	bodyLines = append(bodyLines, lipgloss.NewStyle().Bold(true).Foreground(p.fg).Render(tabNames[m.tab]))
	bodyLines = append(bodyLines, lipgloss.NewStyle().Foreground(p.dim).Render(strings.Repeat("─", max(10, contentW-4))))

	var rawItems []string
	switch m.tab {
	case tabThemes:
		rawItems = m.renderThemesTab(contentW, p)
	case tabDoctor:
		rawItems = m.renderDoctorTab(contentW, p)
	default:
		rawItems = m.renderFieldsTab(contentW, p)
	}
	bodyLines = append(bodyLines, clampViewport(rawItems, m.cursorLineHint(rawItems), maxBodyLines, p.dim)...)

	contentBox := lipgloss.NewStyle().
		Width(contentW).
		Height(paneH).
		MaxHeight(availOuterH).
		Border(lipgloss.RoundedBorder()).
		BorderForeground(p.elev).
		Padding(1, 1).
		Render(strings.Join(bodyLines, "\n"))

	return lipgloss.JoinVertical(
		lipgloss.Left,
		headerBox,
		lipgloss.JoinHorizontal(lipgloss.Top, sidebarBox, " ", contentBox),
		footer,
	)
}

func (m Model) cursorLineHint(lines []string) int {
	if len(lines) == 0 {
		return 0
	}
	idx := m.cursor
	// Field tabs render a 1-line hint right under the selected row — keep both in view
	if m.tab != tabThemes && m.tab != tabDoctor {
		idx = m.cursor + 1
	}
	if idx < 0 {
		return 0
	}
	if idx >= len(lines) {
		return len(lines) - 1
	}
	return idx
}

func clampViewport(lines []string, focusIdx, maxLines int, dimColor lipgloss.Color) []string {
	if len(lines) <= maxLines || maxLines <= 2 {
		return lines
	}
	// Reserve 1 row for subtle scroll indicator when clipping
	budget := max(1, maxLines-1)
	start := 0
	if focusIdx >= budget {
		start = focusIdx - budget + 1
	}
	if start+budget > len(lines) {
		start = max(0, len(lines)-budget)
	}
	end := min(len(lines), start+budget)
	out := make([]string, 0, maxLines)
	out = append(out, lines[start:end]...)
	hint := fmt.Sprintf("  ↕ showing %d–%d of %d (j/k to scroll)", start+1, end, len(lines))
	out = append(out, lipgloss.NewStyle().Foreground(dimColor).Render(hint))
	return out
}

func (m Model) renderHeader(totalW int, p viewPalette) string {
	titleStyle := lipgloss.NewStyle().Bold(true).Foreground(p.fg).Padding(0, 1)
	pillStyle := lipgloss.NewStyle().Foreground(p.accentFg).Background(p.accent).Bold(true).Padding(0, 1)
	metaStyle := lipgloss.NewStyle().Foreground(p.muted).Padding(0, 1)

	modBadge := ""
	if modCount := m.totalModifiedCount(); modCount > 0 {
		modBadge = " " + lipgloss.NewStyle().
			Foreground(p.yellow).
			Bold(true).
			Padding(0, 1).
			Render(fmt.Sprintf("● %d modified", modCount))
	}

	activeThemeLabel := m.activeTheme.Name
	if m.cfg.Appearance.AccentFromWallpaper {
		activeThemeLabel = "Wallpaper Accent"
	}
	headerLeft := titleStyle.Render("nihira-shell") + " " +
		pillStyle.Render(strings.ToUpper(m.cfg.Appearance.SurfaceMode)) +
		metaStyle.Render("● "+activeThemeLabel) +
		modBadge

	return lipgloss.NewStyle().
		Width(totalW).
		Border(lipgloss.RoundedBorder()).
		BorderForeground(p.elev).
		Padding(0, 1).
		Render(headerLeft)
}

func (m Model) renderSidebar(sidebarW, paneH int, p viewPalette) string {
	sideLines := []string{
		lipgloss.NewStyle().Foreground(p.dim).Bold(true).Render("  SECTIONS"),
		"",
	}
	for i, name := range tabNames {
		modDot := ""
		if m.tabModifiedCount(tabID(i)) > 0 {
			modDot = lipgloss.NewStyle().Foreground(p.yellow).Render(" ●")
		}
		if tabID(i) == m.tab {
			row := lipgloss.NewStyle().
				Width(sidebarW - 2).
				Background(p.elev).
				Foreground(p.accent).
				Bold(true).
				Padding(0, 1).
				Render("▌ " + name + modDot)
			sideLines = append(sideLines, row)
		} else {
			row := lipgloss.NewStyle().
				Width(sidebarW - 2).
				Foreground(p.muted).
				Padding(0, 1).
				Render(fmt.Sprintf("%d %s%s", i+1, name, modDot))
			sideLines = append(sideLines, row)
		}
	}

	return lipgloss.NewStyle().
		Width(sidebarW).
		Height(paneH).
		Border(lipgloss.RoundedBorder()).
		BorderForeground(p.elev).
		Padding(1, 0).
		Render(strings.Join(sideLines, "\n"))
}

func (m Model) renderThemesTab(contentW int, p viewPalette) []string {
	var lines []string

	renderThemeRow := func(selected, active bool, name, mode string, swatches []string) string {
		bullet := "  "
		if active {
			bullet = lipgloss.NewStyle().Foreground(p.accent).Render("● ")
		}
		var sw strings.Builder
		for idx, hex := range swatches {
			if idx > 0 {
				sw.WriteString(" ")
			}
			sw.WriteString(lipgloss.NewStyle().Foreground(lipgloss.Color(hex)).Render("██"))
		}
		modeTag := lipgloss.NewStyle().Foreground(p.dim).Render(fmt.Sprintf("%-7s", "["+mode+"]"))
		nameStyle := lipgloss.NewStyle().Foreground(p.muted)
		prefix := "  "
		if selected {
			prefix = lipgloss.NewStyle().Foreground(p.accent).Bold(true).Render("▌ ")
			nameStyle = lipgloss.NewStyle().Foreground(p.fg).Bold(true)
		}
		line := fmt.Sprintf("%s%s%s %s %s", prefix, bullet, nameStyle.Render(fmt.Sprintf("%-17s", name)), modeTag, sw.String())
		return lipgloss.NewStyle().Width(contentW - 4).Render(line)
	}

	wpSwatches := m.wpSwatches
	if len(wpSwatches) == 0 {
		wpSwatches = m.activeTheme.Swatches
	}
	lines = append(lines, renderThemeRow(m.cursor == 0, m.cfg.Appearance.AccentFromWallpaper, "Wallpaper Accent", "auto", wpSwatches))

	for i, t := range m.themes {
		active := !m.cfg.Appearance.AccentFromWallpaper && t.ID == m.cfg.Appearance.Theme
		lines = append(lines, renderThemeRow(i+1 == m.cursor, active, t.Name, t.Mode, t.Swatches))
	}

	lines = append(lines, "")
	if m.cfg.Appearance.Theme != m.defaults.Appearance.Theme || m.cfg.Appearance.AccentFromWallpaper {
		lines = append(lines, lipgloss.NewStyle().Foreground(p.yellow).Render("● Modified from default (Tokyo Night Moon) — press x to reset"))
	} else {
		lines = append(lines, lipgloss.NewStyle().Foreground(p.dim).Render("Press Enter to apply theme or Wallpaper Accent live."))
	}
	return lines
}

func (m Model) renderDoctorTab(contentW int, p viewPalette) []string {
	var lines []string
	innerW := max(36, contentW-4)
	nameW := 18
	maxDetailW := max(12, innerW-2-6-2-nameW-1)
	for i, chk := range m.checks {
		var badge string
		switch chk.Status {
		case doctor.StatusOK:
			badge = lipgloss.NewStyle().Foreground(p.green).Bold(true).Render("✓ OK  ")
		case doctor.StatusWarn:
			badge = lipgloss.NewStyle().Foreground(p.yellow).Bold(true).Render("! WARN")
		default:
			badge = lipgloss.NewStyle().Foreground(p.red).Bold(true).Render("✗ MISS")
		}
		name := chk.Name
		if r := []rune(name); len(r) > nameW {
			name = string(r[:nameW-1]) + "…"
		}
		detail := chk.Detail
		if r := []rune(detail); len(r) > maxDetailW {
			detail = string(r[:maxDetailW-1]) + "…"
		}
		line := fmt.Sprintf("%s  %-*s %s", badge, nameW, name, detail)
		style := lipgloss.NewStyle().Width(innerW).Padding(0, 1)
		if i == m.cursor {
			style = style.Background(p.elev).Foreground(p.fg)
		} else {
			style = style.Foreground(p.muted)
		}
		lines = append(lines, style.Render(line))
	}
	lines = append(lines, "")
	tip := "Tip: `nihira-shell doctor --lua` prints Hyprland snippets."
	lines = append(lines, lipgloss.NewStyle().Foreground(p.dim).Render(tip))
	return lines
}

func (m Model) renderFieldsTab(contentW int, p viewPalette) []string {
	var lines []string
	fields := m.fieldsForTab(m.tab)
	for i, f := range fields {
		selected := i == m.cursor
		modified := f.isModified(&m.cfg, &m.defaults)
		valStr := m.renderFieldValue(f, selected, p)

		modMark := "  "
		if modified {
			modMark = lipgloss.NewStyle().Foreground(p.yellow).Bold(true).Render("● ")
		}

		prefix := "  "
		labelStyle := lipgloss.NewStyle().Foreground(p.muted)
		if selected {
			prefix = lipgloss.NewStyle().Foreground(p.accent).Bold(true).Render("▌ ")
			labelStyle = lipgloss.NewStyle().Foreground(p.fg).Bold(true)
		}

		line := prefix + modMark + labelStyle.Render(fmt.Sprintf("%-20s", f.label)) + "  " + valStr
		lines = append(lines, lipgloss.NewStyle().Width(contentW-4).Render(line))

		if selected {
			maxHintW := max(24, contentW-8)
			if modified {
				rawHint := fmt.Sprintf("↳ %s · default: %s (x reset)", f.hint, f.formatDefault(&m.defaults))
				if len(rawHint) > maxHintW {
					rawHint = rawHint[:maxHintW-1] + "…"
				}
				lines = append(lines, lipgloss.NewStyle().Foreground(p.yellow).Padding(0, 2).Render(rawHint))
			} else if f.hint != "" {
				rawHint := "↳ " + f.hint
				if len(rawHint) > maxHintW {
					rawHint = rawHint[:maxHintW-1] + "…"
				}
				lines = append(lines, lipgloss.NewStyle().Foreground(p.dim).Padding(0, 2).Render(rawHint))
			}
		}
	}
	return lines
}

func (m Model) renderFooter(totalW int, p viewPalette) string {
	statusColor := p.green
	if m.statusIsErr {
		statusColor = p.red
	} else if m.confirmAction != "" {
		statusColor = p.yellow
	}
	statusText := lipgloss.NewStyle().Foreground(statusColor).Render("● " + m.statusMsg)
	helpRaw := "Tab/1-9 tabs · j/k move · h/l adjust · x/X/Ctrl+R reset · g glass · r reload · q quit"
	if len(helpRaw) > totalW-2 {
		helpRaw = "Tab/1-9 tabs · j/k move · h/l edit · x reset · g glass · r reload · q quit"
	}
	helpText := lipgloss.NewStyle().Foreground(p.dim).Render(helpRaw)
	return lipgloss.NewStyle().Width(totalW).Padding(0, 1).Render(statusText + "\n" + helpText)
}

func (m Model) renderFieldValue(f field, selected bool, p viewPalette) string {
	switch f.kind {
	case kindToggle:
		if f.getBool(&m.cfg) {
			return lipgloss.NewStyle().Foreground(p.accent).Bold(true).Render("[● ON ]")
		}
		return lipgloss.NewStyle().Foreground(p.dim).Render("[○ OFF]")

	case kindInt:
		v := f.getInt(&m.cfg)
		bar := renderSlider(float64(v), f.min, f.max, 14, p.accent, p.dim)
		return fmt.Sprintf("%s  %d%s", bar, v, f.unit)

	case kindFloat:
		v := f.getFloat(&m.cfg)
		bar := renderSlider(v, f.min, f.max, 14, p.accent, p.dim)
		return fmt.Sprintf("%s  %.2f%s", bar, v, f.unit)

	case kindChoice:
		cur := f.getStr(&m.cfg)
		var parts []string
		for _, opt := range f.choices {
			if opt == cur {
				parts = append(parts, lipgloss.NewStyle().Foreground(p.accent).Bold(true).Render("["+opt+"]"))
			} else {
				parts = append(parts, lipgloss.NewStyle().Foreground(p.dim).Render(opt))
			}
		}
		return strings.Join(parts, " ")

	case kindText:
		if selected && m.editing {
			return lipgloss.NewStyle().Background(p.surf).Foreground(p.accent).Render(" " + m.editBuf + "▏ ")
		}
		val := f.getStr(&m.cfg)
		if val == "" {
			return lipgloss.NewStyle().Foreground(p.dim).Italic(true).Render("(none — Enter to edit)")
		}
		return lipgloss.NewStyle().Foreground(p.fg).Render(val)
	}
	return ""
}

func renderSlider(val, minV, maxV float64, width int, accent, dim lipgloss.Color) string {
	ratio := 0.0
	if maxV > minV {
		ratio = (val - minV) / (maxV - minV)
	}
	if ratio < 0 {
		ratio = 0
	}
	if ratio > 1 {
		ratio = 1
	}
	filled := int(math.Round(ratio * float64(width)))
	empty := width - filled
	return lipgloss.NewStyle().Foreground(accent).Render(strings.Repeat("━", filled)) +
		lipgloss.NewStyle().Foreground(dim).Render(strings.Repeat("─", empty))
}
