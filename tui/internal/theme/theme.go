package theme

import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"image"
	_ "image/jpeg"
	_ "image/png"
	"io"
	"math"
	"net/http"
	"net/url"
	"os"
	"os/exec"
	"path/filepath"
	"sort"
	"strings"
	"time"

	_ "golang.org/x/image/webp"
)

type Colors struct {
	BgSolid         string `json:"bgSolid"`
	BgGlass         string `json:"bgGlass"`
	Surface         string `json:"surface"`
	SurfaceElevated string `json:"surfaceElevated"`
	SurfaceHover    string `json:"surfaceHover"`
	Border          string `json:"border"`
	Fg              string `json:"fg"`
	FgMuted         string `json:"fgMuted"`
	FgDim           string `json:"fgDim"`
	Accent          string `json:"accent"`
	AccentFg        string `json:"accentFg"`
	Red             string `json:"red"`
	Orange          string `json:"orange"`
	Yellow          string `json:"yellow"`
	Green           string `json:"green"`
	Cyan            string `json:"cyan"`
	Blue            string `json:"blue"`
	Purple          string `json:"purple"`
}

type Theme struct {
	ID       string   `json:"id"`
	Name     string   `json:"name"`
	Mode     string   `json:"mode"`
	Colors   Colors   `json:"colors"`
	Swatches []string `json:"swatches"`
}

func Fallback() Theme {
	return Theme{
		ID:   "tokyo-night-moon",
		Name: "Tokyo Night Moon",
		Mode: "dark",
		Colors: Colors{
			BgSolid:         "#07080d",
			BgGlass:         "#0c0f1a",
			Surface:         "#151826",
			SurfaceElevated: "#1e2236",
			SurfaceHover:    "#292f4a",
			Border:          "#c8d3f5",
			Fg:              "#e2e8ff",
			FgMuted:         "#8b95c4",
			FgDim:           "#58618a",
			Accent:          "#82aaff",
			AccentFg:        "#0b0d17",
			Red:             "#ff757f",
			Orange:          "#ff966c",
			Yellow:          "#ffc777",
			Green:           "#c3e88d",
			Cyan:            "#86e1fc",
			Blue:            "#82aaff",
			Purple:          "#c099ff",
		},
		Swatches: []string{"#ff757f", "#ffc777", "#c3e88d", "#86e1fc", "#82aaff", "#c099ff"},
	}
}

func Load(themesDir, id string) (Theme, error) {
	path := filepath.Join(themesDir, id+".json")
	data, err := os.ReadFile(path)
	if err != nil {
		return Fallback(), err
	}
	var t Theme
	if err := json.Unmarshal(data, &t); err != nil {
		return Fallback(), err
	}
	if t.ID == "" {
		t.ID = id
	}
	if t.Name == "" {
		t.Name = t.ID
	}
	if t.Mode == "" {
		t.Mode = "dark"
	}
	return t, nil
}

func List(themesDir string) ([]Theme, error) {
	entries, err := os.ReadDir(themesDir)
	if err != nil {
		return []Theme{Fallback()}, nil
	}
	var themes []Theme
	for _, entry := range entries {
		if entry.IsDir() || !strings.HasSuffix(entry.Name(), ".json") {
			continue
		}
		id := strings.TrimSuffix(entry.Name(), ".json")
		t, err := Load(themesDir, id)
		if err != nil {
			continue
		}
		themes = append(themes, t)
	}
	if len(themes) == 0 {
		return []Theme{Fallback()}, nil
	}
	sort.Slice(themes, func(i, j int) bool {
		return strings.ToLower(themes[i].Name) < strings.ToLower(themes[j].Name)
	})
	return themes, nil
}

// ExtractPaletteFromSource resolves local paths, file:// URIs, or remote http(s)://
// album art URLs (cached in /tmp/nihira-shell-art) and extracts palette hexes.
// When vibrant is true, colors are boosted into luminous aurora/glow tones ideal for
// additive screen-blended visualizers (never muddy olive/grey even on B&W album art).
func ExtractPaletteFromSource(src string, darkMode bool, count int) ([]string, error) {
	return ExtractPaletteFromSourceOpts(src, darkMode, count, false)
}

func ExtractPaletteFromSourceOpts(src string, darkMode bool, count int, vibrant bool) ([]string, error) {
	clean := strings.TrimSpace(src)
	if clean == "" {
		return nil, fmt.Errorf("empty media source")
	}
	if strings.HasPrefix(clean, "file://") {
		if u, err := url.Parse(clean); err == nil && u.Path != "" {
			clean = u.Path
		} else {
			clean = strings.TrimPrefix(clean, "file://")
		}
	} else if strings.HasPrefix(clean, "http://") || strings.HasPrefix(clean, "https://") {
		cacheDir := filepath.Join(os.TempDir(), "nihira-shell-art")
		_ = os.MkdirAll(cacheDir, 0o700)
		sum := sha256.Sum256([]byte(clean))
		cached := filepath.Join(cacheDir, hex.EncodeToString(sum[:12])+".img")
		if _, err := os.Stat(cached); err != nil {
			client := &http.Client{Timeout: 3 * time.Second}
			resp, err := client.Get(clean)
			if err != nil {
				return nil, err
			}
			defer resp.Body.Close()
			if resp.StatusCode != http.StatusOK {
				return nil, fmt.Errorf("http %d", resp.StatusCode)
			}
			data, err := io.ReadAll(io.LimitReader(resp.Body, 8<<20))
			if err != nil {
				return nil, err
			}
			_ = os.WriteFile(cached, data, 0o600)
		}
		clean = cached
	}
	if vibrant {
		return ExtractVisualizerPalette(clean, count)
	}
	return ExtractPalette(clean, darkMode, count)
}

// ExtractVisualizerPalette extracts vivid, luminous colors faithfully from an image's
// real dominant hues (using cohesive analogous harmonies when a cover is monochromatic,
// NEVER inventing random opposite-wheel colors like red on a blue album cover).
func ExtractVisualizerPalette(imagePath string, count int) ([]string, error) {
	if count <= 0 {
		count = 6
	}
	f, err := os.Open(imagePath)
	if err != nil {
		return nil, err
	}
	defer f.Close()

	img, _, err := image.Decode(f)
	if err != nil {
		return nil, fmt.Errorf("decode image: %w", err)
	}

	bounds := img.Bounds()
	w, h := bounds.Dx(), bounds.Dy()
	if w <= 0 || h <= 0 {
		return nil, fmt.Errorf("empty image")
	}

	const targetSamples = 64
	stepX := max(1, w/targetSamples)
	stepY := max(1, h/targetSamples)

	type bucket struct {
		weight float64
		sumSin float64
		sumCos float64
		sumS   float64
		sumL   float64
	}
	const numBuckets = 36 // 10-degree hue bins for crisp fidelity to real album hues
	buckets := make([]bucket, numBuckets)

	for y := bounds.Min.Y; y < bounds.Max.Y; y += stepY {
		for x := bounds.Min.X; x < bounds.Max.X; x += stepX {
			r16, g16, b16, a16 := img.At(x, y).RGBA()
			if a16 < 0x8000 {
				continue
			}
			r := float64(r16>>8) / 255.0
			g := float64(g16>>8) / 255.0
			b := float64(b16>>8) / 255.0
			hue, sat, lig := rgbToHSL(r, g, b)

			// Ignore pure white/black paper & near-grey ink
			if sat < 0.14 || lig < 0.08 || lig > 0.92 {
				continue
			}
			lightScore := 1.0 - math.Abs(lig-0.50)*1.4
			if lightScore < 0.12 {
				lightScore = 0.12
			}
			weight := sat * sat * lightScore

			idx := int(math.Floor(hue/360.0*numBuckets)) % numBuckets
			if idx < 0 {
				idx += numBuckets
			}
			rad := hue * math.Pi / 180.0
			buckets[idx].weight += weight
			buckets[idx].sumSin += math.Sin(rad) * weight
			buckets[idx].sumCos += math.Cos(rad) * weight
			buckets[idx].sumS += sat * weight
			buckets[idx].sumL += lig * weight
		}
	}

	sort.Slice(buckets, func(i, j int) bool {
		return buckets[i].weight > buckets[j].weight
	})

	// Only accept real secondary hues that have meaningful presence (>= 8% of top bucket)
	topWeight := 0.0
	if len(buckets) > 0 {
		topWeight = buckets[0].weight
	}

	type huePick struct {
		h float64
		s float64
		l float64
	}
	var picks []huePick
	for _, b := range buckets {
		if b.weight <= 0 || (topWeight > 0 && b.weight < topWeight*0.08) || len(picks) >= count {
			break
		}
		avgH := math.Atan2(b.sumSin, b.sumCos) * 180.0 / math.Pi
		if avgH < 0 {
			avgH += 360.0
		}
		tooClose := false
		for _, p := range picks {
			d := math.Abs(avgH - p.h)
			if d > 180 {
				d = 360 - d
			}
			if d < 20 {
				tooClose = true
				break
			}
		}
		if tooClose {
			continue
		}
		rawS := b.sumS / b.weight
		rawL := b.sumL / b.weight
		// Keep faithful hue, boost into clean luminous light-emitter range
		glowS := clamp(rawS*1.22+0.24, 0.72, 0.94)
		glowL := clamp(rawL*0.75+0.12, 0.46, 0.62)
		picks = append(picks, huePick{h: avgH, s: glowS, l: glowL})
	}

	// Truly grayscale cover fallback: cool icy silver-cyan / deep ocean tones
	if len(picks) == 0 {
		picks = append(picks, huePick{h: 202, s: 0.76, l: 0.54})
	}

	// Fill remaining slots with COHESIVE ANALOGOUS harmonies around the cover's real dominant hue.
	// When the dominant hue sits in cool cyan/teal (160..220), bias toward sapphire/indigo/violet
	// rather than dipping into olive-green so the glow stays clean and jewel-like.
	anchor := picks[0]
	analogous := []struct {
		dh float64
		dl float64
	}{
		{24, 0.04},
		{-22, -0.04},
		{44, 0.02},
		{-38, 0.06},
		{58, -0.04},
		{-54, 0.02},
	}
	if anchor.h >= 160 && anchor.h <= 220 {
		analogous = []struct {
			dh float64
			dl float64
		}{
			{26, 0.02},
			{52, 0.04},
			{-16, 0.05},
			{76, 0.00},
			{98, 0.02},
			{-32, 0.02},
		}
	}
	for _, a := range analogous {
		if len(picks) >= count {
			break
		}
		h := math.Mod(anchor.h+a.dh+360, 360)
		// Avoid duplicating an existing extracted hue
		dup := false
		for _, p := range picks {
			d := math.Abs(h - p.h)
			if d > 180 {
				d = 360 - d
			}
			if d < 14 {
				dup = true
				break
			}
		}
		if dup {
			continue
		}
		l := clamp(anchor.l+a.dl, 0.44, 0.66)
		s := clamp(anchor.s*0.95, 0.68, 0.94)
		picks = append(picks, huePick{h: h, s: s, l: l})
	}

	out := make([]string, 0, len(picks))
	for _, p := range picks {
		r, g, b := hslToRGB(p.h, p.s, p.l)
		out = append(out, fmt.Sprintf("#%02x%02x%02x", uint8(math.Round(r*255)), uint8(math.Round(g*255)), uint8(math.Round(b*255))))
	}
	return out, nil
}

// ExtractAccent computes a vibrant UI-ready hex accent color directly from an image file
// without any external dependencies (wallust/matugen/ImageMagick).
func ExtractAccent(imagePath string, darkMode bool) (string, error) {
	pal, err := ExtractPalette(imagePath, darkMode, 1)
	if err != nil {
		return "", err
	}
	return pal[0], nil
}

// ExtractPalette extracts up to `count` distinct vibrant, high-contrast hex colors
// directly from an image file (primary accent first, followed by distinct secondary hues).
func ExtractPalette(imagePath string, darkMode bool, count int) ([]string, error) {
	if count <= 0 {
		count = 6
	}
	f, err := os.Open(imagePath)
	if err != nil {
		return nil, err
	}
	defer f.Close()

	img, _, err := image.Decode(f)
	if err != nil {
		return nil, fmt.Errorf("decode image: %w", err)
	}

	bounds := img.Bounds()
	w := bounds.Dx()
	h := bounds.Dy()
	if w <= 0 || h <= 0 {
		return nil, fmt.Errorf("empty image")
	}

	const targetSamples = 64
	stepX := max(1, w/targetSamples)
	stepY := max(1, h/targetSamples)

	type bucket struct {
		idx    int
		weight float64
		sumSin float64
		sumCos float64
		sumS   float64
		sumL   float64
	}
	const numBuckets = 24
	buckets := make([]bucket, numBuckets)
	for i := range buckets {
		buckets[i].idx = i
	}

	for y := bounds.Min.Y; y < bounds.Max.Y; y += stepY {
		for x := bounds.Min.X; x < bounds.Max.X; x += stepX {
			r16, g16, b16, a16 := img.At(x, y).RGBA()
			if a16 < 0x8000 {
				continue
			}
			r := float64(r16>>8) / 255.0
			g := float64(g16>>8) / 255.0
			b := float64(b16>>8) / 255.0
			hue, sat, lig := rgbToHSL(r, g, b)

			if sat < 0.16 || lig < 0.12 || lig > 0.88 {
				continue
			}

			lightScore := 1.0 - math.Abs(lig-0.52)*1.5
			if lightScore < 0.1 {
				lightScore = 0.1
			}
			weight := sat * sat * lightScore

			idx := int(math.Floor(hue/360.0*numBuckets)) % numBuckets
			if idx < 0 {
				idx += numBuckets
			}
			rad := hue * math.Pi / 180.0
			buckets[idx].weight += weight
			buckets[idx].sumSin += math.Sin(rad) * weight
			buckets[idx].sumCos += math.Cos(rad) * weight
			buckets[idx].sumS += sat * weight
			buckets[idx].sumL += lig * weight
		}
	}

	sort.Slice(buckets, func(i, j int) bool {
		return buckets[i].weight > buckets[j].weight
	})

	type pickedColor struct {
		hue float64
		sat float64
		lig float64
		hex string
	}
	var picked []pickedColor

	formatColor := func(h, s, l float64) string {
		r, g, bl := hslToRGB(h, s, l)
		return fmt.Sprintf("#%02x%02x%02x", uint8(math.Round(r*255)), uint8(math.Round(g*255)), uint8(math.Round(bl*255)))
	}

	for _, b := range buckets {
		if b.weight <= 0 || len(picked) >= count {
			break
		}
		avgHue := math.Atan2(b.sumSin, b.sumCos) * 180.0 / math.Pi
		if avgHue < 0 {
			avgHue += 360.0
		}
		// Keep palette dots visually distinct (at least 26 degrees apart on the hue wheel)
		tooClose := false
		for _, p := range picked {
			diff := math.Abs(avgHue - p.hue)
			if diff > 180 {
				diff = 360 - diff
			}
			if diff < 26 {
				tooClose = true
				break
			}
		}
		if tooClose {
			continue
		}
		avgSat := clamp(b.sumS/b.weight, 0.45, 0.85)
		avgLig := b.sumL / b.weight
		if darkMode {
			avgLig = clamp(avgLig, 0.60, 0.74)
		} else {
			avgLig = clamp(avgLig, 0.36, 0.50)
		}
		picked = append(picked, pickedColor{
			hue: avgHue,
			sat: avgSat,
			lig: avgLig,
			hex: formatColor(avgHue, avgSat, avgLig),
		})
	}

	if len(picked) == 0 {
		defHue := 218.0
		defLig := 0.68
		if !darkMode {
			defLig = 0.45
		}
		picked = append(picked, pickedColor{hue: defHue, sat: 0.72, lig: defLig, hex: formatColor(defHue, 0.72, defLig)})
	}

	// If wallpaper is monochromatic and yielded fewer than `count` distinct buckets,
	// fill remaining slots with clean high-contrast analogous harmonies of the primary accent
	base := picked[0]
	offsets := []float64{30, -30, 60, -60, 180}
	for i := 0; len(picked) < count && i < len(offsets); i++ {
		h := math.Mod(base.hue+offsets[i]+360, 360)
		l := clamp(base.lig+float64((i%2)*2-1)*0.04, 0.55, 0.78)
		if !darkMode {
			l = clamp(base.lig+float64((i%2)*2-1)*0.04, 0.34, 0.52)
		}
		picked = append(picked, pickedColor{hue: h, sat: clamp(base.sat*0.85, 0.40, 0.80), lig: l, hex: formatColor(h, clamp(base.sat*0.85, 0.40, 0.80), l)})
	}

	out := make([]string, len(picked))
	for i, p := range picked {
		out[i] = p.hex
	}
	return out, nil
}

// HookContext describes the active theme and surface state passed to onThemeChange hooks.
type HookContext struct {
	ThemeID      string
	ThemeMode    string
	SurfaceMode  string
	Accent       string
	GlassOpacity float64
	Trigger      string // "theme" | "surface" | "accent" | "sync" | "startup"
}

// IsValidHex6 reports whether s is a 6-digit RGB hex color prefixed with '#'.
func IsValidHex6(s string) bool {
	if len(s) != 7 || s[0] != '#' {
		return false
	}
	for i := 1; i < 7; i++ {
		c := s[i]
		isHex := (c >= '0' && c <= '9') || (c >= 'a' && c <= 'f') || (c >= 'A' && c <= 'F')
		if !isHex {
			return false
		}
	}
	return true
}

// ResolveAccent computes the effective accent hex matching Theme.qml precedence:
// accentOverride -> extractedAccent (when accentFromWallpaper is enabled) -> theme default accent.
func ResolveAccent(t Theme, accentOverride string, accentFromWallpaper bool, extractedAccent string) string {
	if custom := strings.TrimSpace(accentOverride); IsValidHex6(custom) {
		return custom
	}
	if accentFromWallpaper {
		if extracted := strings.TrimSpace(extractedAccent); IsValidHex6(extracted) {
			return extracted
		}
	}
	return t.Colors.Accent
}

func sanitizeHookToken(s string) string {
	var b strings.Builder
	b.Grow(len(s))
	for i := 0; i < len(s); i++ {
		c := s[i]
		if (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '-' || c == '_' || c == '.' {
			b.WriteByte(c)
		}
	}
	return b.String()
}

func buildHookCmd(hookCmd string, ctx HookContext) *exec.Cmd {
	trimmed := strings.TrimSpace(hookCmd)
	if trimmed == "" {
		return nil
	}

	trigger := sanitizeHookToken(ctx.Trigger)
	if trigger == "" {
		trigger = "theme"
	}
	safeID := sanitizeHookToken(ctx.ThemeID)
	safeMode := "dark"
	if ctx.ThemeMode == "light" {
		safeMode = "light"
	}
	safeSurface := "solid"
	if ctx.SurfaceMode == "glass" {
		safeSurface = "glass"
	}
	safeAccent := ""
	if IsValidHex6(ctx.Accent) {
		safeAccent = ctx.Accent
	}
	opacityStr := fmt.Sprintf("%.2f", ctx.GlassOpacity)

	// Note: prefer $NIHIRA_ACCENT over unquoted {accent}, since '#' starts a shell comment in sh.
	expanded := strings.NewReplacer(
		"{id}", safeID,
		"{mode}", safeMode,
		"{surface}", safeSurface,
		"{accent}", safeAccent,
		"{opacity}", opacityStr,
		"{trigger}", trigger,
	).Replace(trimmed)

	cmd := exec.Command("sh", "-c", expanded)
	cmd.Env = append(os.Environ(),
		"NIHIRA_THEME="+safeID,
		"NIHIRA_MODE="+safeMode,
		"NIHIRA_SURFACE="+safeSurface,
		"NIHIRA_ACCENT="+safeAccent,
		"NIHIRA_GLASS_OPACITY="+opacityStr,
		"NIHIRA_TRIGGER="+trigger,
	)
	return cmd
}

// RunHook executes an optional user hook command asynchronously and reaps it on completion.
func RunHook(hookCmd string, ctx HookContext) error {
	cmd := buildHookCmd(hookCmd, ctx)
	if cmd == nil {
		return nil
	}
	if err := cmd.Start(); err != nil {
		return err
	}
	go func() { _ = cmd.Wait() }()
	return nil
}

// RunHookWait executes an optional user hook command synchronously and streams its output.
func RunHookWait(hookCmd string, ctx HookContext) error {
	cmd := buildHookCmd(hookCmd, ctx)
	if cmd == nil {
		return nil
	}
	cmd.Stdout = os.Stdout
	cmd.Stderr = os.Stderr
	return cmd.Run()
}

func rgbToHSL(r, g, b float64) (h, s, l float64) {
	maxC := math.Max(r, math.Max(g, b))
	minC := math.Min(r, math.Min(g, b))
	l = (maxC + minC) / 2.0
	if maxC == minC {
		return 0, 0, l
	}
	d := maxC - minC
	if l > 0.5 {
		s = d / (2.0 - maxC - minC)
	} else {
		s = d / (maxC + minC)
	}
	switch maxC {
	case r:
		h = (g - b) / d
		if g < b {
			h += 6
		}
	case g:
		h = (b-r)/d + 2
	case b:
		h = (r-g)/d + 4
	}
	h *= 60
	return h, s, l
}

func hslToRGB(h, s, l float64) (r, g, b float64) {
	if s == 0 {
		return l, l, l
	}
	var q float64
	if l < 0.5 {
		q = l * (1 + s)
	} else {
		q = l + s - l*s
	}
	p := 2*l - q
	hk := h / 360.0
	return hueToRGB(p, q, hk+1.0/3.0), hueToRGB(p, q, hk), hueToRGB(p, q, hk-1.0/3.0)
}

func hueToRGB(p, q, t float64) float64 {
	if t < 0 {
		t += 1
	}
	if t > 1 {
		t -= 1
	}
	if t < 1.0/6.0 {
		return p + (q-p)*6*t
	}
	if t < 1.0/2.0 {
		return q
	}
	if t < 2.0/3.0 {
		return p + (q-p)*(2.0/3.0-t)*6
	}
	return p
}

func clamp(v, lo, hi float64) float64 {
	if v < lo {
		return lo
	}
	if v > hi {
		return hi
	}
	return v
}
