package wallpaper

import (
	"crypto/sha256"
	"encoding/hex"
	"fmt"
	"image"
	"image/color"
	_ "image/jpeg"
	"image/png"
	"math"
	"os"
	"path/filepath"

	_ "golang.org/x/image/webp"
)

// RenderFrostedPatch generates a cached, background-harmonic luminous frosted-glass
// wallpaper patch matching the exact center boxW x boxH region of a monW x monH monitor
// (identical HSL frost algorithm to hyprlock-clock.py, pure Go, zero external deps).
func RenderFrostedPatch(wallpaperPath string, monW, monH, boxW, boxH int) (string, error) {
	if monW <= 0 {
		monW = 1920
	}
	if monH <= 0 {
		monH = 1080
	}
	if boxW <= 0 || boxW > monW {
		boxW = min(monW, 960)
	}
	if boxH <= 0 || boxH > monH {
		boxH = min(monH, 360)
	}

	expanded := ExpandPath(wallpaperPath)
	mtime := "none"
	if expanded != "" {
		if st, err := os.Stat(expanded); err == nil {
			mtime = fmt.Sprintf("%d-%d", st.Size(), st.ModTime().UnixNano())
		} else {
			expanded = ""
		}
	}

	cacheDir := filepath.Join(os.TempDir(), "nihira-shell-art")
	_ = os.MkdirAll(cacheDir, 0o700)
	keyRaw := fmt.Sprintf("frost-v1|%s|%s|%dx%d|%dx%d", expanded, mtime, monW, monH, boxW, boxH)
	sum := sha256.Sum256([]byte(keyRaw))
	outPath := filepath.Join(cacheDir, "frost-"+hex.EncodeToString(sum[:12])+".png")

	if _, err := os.Stat(outPath); err == nil {
		return outPath, nil
	}

	// Render at 1/3 resolution (blurred anyway -> ~2ms runtime, crisp & silky when stretched cleanly)
	const div = 3
	outW := max(48, (boxW+div-1)/div)
	outH := max(24, (boxH+div-1)/div)
	const pad = 16 // margin so Gaussian blur never darkens edges
	workW := outW + 2*pad
	workH := outH + 2*pad

	buf := make([]float64, workW*workH*3)

	if expanded != "" {
		f, err := os.Open(expanded)
		if err == nil {
			defer f.Close()
			if img, _, decErr := image.Decode(f); decErr == nil {
				sampleCoverPatch(img, monW, monH, boxW, boxH, outW, outH, pad, buf)
			} else {
				fillNeutralFrost(workW, workH, buf)
			}
		} else {
			fillNeutralFrost(workW, workH, buf)
		}
	} else {
		fillNeutralFrost(workW, workH, buf)
	}

	// 3-pass separable box blur (radius 10 at 1/3 scale ≈ Gaussian sigma 26px at 1:1)
	boxBlur3(buf, workW, workH, 10)

	// Compute mean RGB of cropped patch for subtle ambient harmony
	var sumR, sumG, sumB float64
	nPix := float64(outW * outH)
	for y := 0; y < outH; y++ {
		for x := 0; x < outW; x++ {
			idx := ((y+pad)*workW + (x + pad)) * 3
			sumR += buf[idx]
			sumG += buf[idx+1]
			sumB += buf[idx+2]
		}
	}
	_, meanS, _ := rgbToHSL(sumR/nPix, sumG/nPix, sumB/nPix)

	// Background-harmonic luminous frost transform (preserves & lifts wallpaper colors into crisp glass)
	dst := image.NewRGBA(image.Rect(0, 0, outW, outH))
	for y := 0; y < outH; y++ {
		for x := 0; x < outW; x++ {
			idx := ((y+pad)*workW + (x + pad)) * 3
			h, s, l := rgbToHSL(buf[idx], buf[idx+1], buf[idx+2])

			sOut := clamp01(s*1.25+0.06*meanS*(1.0-s)) * 0.92
			neutralBright := clamp01((l-0.72)/0.25) * clamp01(1.0-s*4.0)
			sOut *= (1.0 - neutralBright*0.75)

			lOut := clampRange(0.60+0.37*math.Pow(clamp01(l), 0.65), 0.60, 0.97)
			r, g, b := hslToRGB(h, sOut, lOut)
			dst.SetRGBA(x, y, color.RGBA{
				R: uint8(math.Round(clamp01(r) * 255)),
				G: uint8(math.Round(clamp01(g) * 255)),
				B: uint8(math.Round(clamp01(b) * 255)),
				A: 255,
			})
		}
	}

	tmp := outPath + ".tmp"
	of, err := os.Create(tmp)
	if err != nil {
		return "", err
	}
	if err := png.Encode(of, dst); err != nil {
		_ = of.Close()
		_ = os.Remove(tmp)
		return "", err
	}
	if err := of.Close(); err != nil {
		_ = os.Remove(tmp)
		return "", err
	}
	if err := os.Rename(tmp, outPath); err != nil {
		_ = os.Remove(tmp)
		return "", err
	}
	return outPath, nil
}

func sampleCoverPatch(img image.Image, monW, monH, boxW, boxH, outW, outH, pad int, buf []float64) {
	b := img.Bounds()
	iw := float64(b.Dx())
	ih := float64(b.Dy())
	if iw <= 0 || ih <= 0 {
		fillNeutralFrost(outW+2*pad, outH+2*pad, buf)
		return
	}

	// Exact PreserveAspectCrop mapping from screen logical coordinates to source image pixels
	scale := math.Max(float64(monW)/iw, float64(monH)/ih)
	scaledW := iw * scale
	scaledH := ih * scale
	offX := (scaledW - float64(monW)) * 0.5
	offY := (scaledH - float64(monH)) * 0.5

	boxLeft := float64(monW-boxW) * 0.5
	boxTop := float64(monH-boxH) * 0.5
	stepX := float64(boxW) / float64(outW)
	stepY := float64(boxH) / float64(outH)

	workW := outW + 2*pad
	workH := outH + 2*pad

	for wy := 0; wy < workH; wy++ {
		syScreen := boxTop + (float64(wy-pad)+0.5)*stepY
		srcY := int(math.Round((syScreen+offY)/scale)) + b.Min.Y
		if srcY < b.Min.Y {
			srcY = b.Min.Y
		} else if srcY >= b.Max.Y {
			srcY = b.Max.Y - 1
		}
		for wx := 0; wx < workW; wx++ {
			sxScreen := boxLeft + (float64(wx-pad)+0.5)*stepX
			srcX := int(math.Round((sxScreen+offX)/scale)) + b.Min.X
			if srcX < b.Min.X {
				srcX = b.Min.X
			} else if srcX >= b.Max.X {
				srcX = b.Max.X - 1
			}
			r16, g16, b16, _ := img.At(srcX, srcY).RGBA()
			idx := (wy*workW + wx) * 3
			buf[idx] = float64(r16>>8) / 255.0
			buf[idx+1] = float64(g16>>8) / 255.0
			buf[idx+2] = float64(b16>>8) / 255.0
		}
	}
}

func fillNeutralFrost(w, h int, buf []float64) {
	for y := 0; y < h; y++ {
		t := float64(y) / float64(max(1, h-1))
		v := 0.38 - 0.14*t
		for x := 0; x < w; x++ {
			idx := (y*w + x) * 3
			buf[idx] = v * 0.92
			buf[idx+1] = v * 0.98
			buf[idx+2] = v * 1.12
		}
	}
}

func boxBlur3(buf []float64, w, h, r int) {
	tmp := make([]float64, len(buf))
	for pass := 0; pass < 3; pass++ {
		// Horizontal pass (buf -> tmp)
		for y := 0; y < h; y++ {
			rowOff := y * w * 3
			var sr, sg, sb float64
			for dx := -r; dx <= r; dx++ {
				cx := clampInt(dx, 0, w-1)
				idx := rowOff + cx*3
				sr += buf[idx]
				sg += buf[idx+1]
				sb += buf[idx+2]
			}
			inv := 1.0 / float64(2*r+1)
			for x := 0; x < w; x++ {
				dstIdx := rowOff + x*3
				tmp[dstIdx] = sr * inv
				tmp[dstIdx+1] = sg * inv
				tmp[dstIdx+2] = sb * inv

				remX := clampInt(x-r, 0, w-1)
				addX := clampInt(x+r+1, 0, w-1)
				rIdx := rowOff + remX*3
				aIdx := rowOff + addX*3
				sr += buf[aIdx] - buf[rIdx]
				sg += buf[aIdx+1] - buf[rIdx+1]
				sb += buf[aIdx+2] - buf[rIdx+2]
			}
		}
		// Vertical pass (tmp -> buf)
		for x := 0; x < w; x++ {
			var sr, sg, sb float64
			for dy := -r; dy <= r; dy++ {
				cy := clampInt(dy, 0, h-1)
				idx := (cy*w + x) * 3
				sr += tmp[idx]
				sg += tmp[idx+1]
				sb += tmp[idx+2]
			}
			inv := 1.0 / float64(2*r+1)
			for y := 0; y < h; y++ {
				dstIdx := (y*w + x) * 3
				buf[dstIdx] = sr * inv
				buf[dstIdx+1] = sg * inv
				buf[dstIdx+2] = sb * inv

				remY := clampInt(y-r, 0, h-1)
				addY := clampInt(y+r+1, 0, h-1)
				rIdx := (remY*w + x) * 3
				aIdx := (addY*w + x) * 3
				sr += tmp[aIdx] - tmp[rIdx]
				sg += tmp[aIdx+1] - tmp[rIdx+1]
				sb += tmp[aIdx+2] - tmp[rIdx+2]
			}
		}
	}
}

func rgbToHSL(r, g, b float64) (h, s, l float64) {
	maxC := math.Max(r, math.Max(g, b))
	minC := math.Min(r, math.Min(g, b))
	l = (maxC + minC) * 0.5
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
	return h, clamp01(s), clamp01(l)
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
	hk := math.Mod(h+360, 360) / 360.0
	return hueRGB(p, q, hk+1.0/3.0), hueRGB(p, q, hk), hueRGB(p, q, hk-1.0/3.0)
}

func hueRGB(p, q, t float64) float64 {
	if t < 0 {
		t += 1
	}
	if t > 1 {
		t -= 1
	}
	if t < 1.0/6.0 {
		return p + (q-p)*6*t
	}
	if t < 0.5 {
		return q
	}
	if t < 2.0/3.0 {
		return p + (q-p)*(2.0/3.0-t)*6
	}
	return p
}

func clamp01(v float64) float64 { return clampRange(v, 0, 1) }

func clampRange(v, lo, hi float64) float64 {
	if v < lo {
		return lo
	}
	if v > hi {
		return hi
	}
	return v
}

func clampInt(v, lo, hi int) int {
	if v < lo {
		return lo
	}
	if v > hi {
		return hi
	}
	return v
}
