package clip

import (
	"bytes"
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"strings"
)

type Entry struct {
	ID        string `json:"id"`
	Backend   string `json:"backend"`
	Kind      string `json:"kind"` // "text" | "image"
	Preview   string `json:"preview"`
	Meta      string `json:"meta"`
	ImagePath string `json:"imagePath"`
	Pinned    bool   `json:"pinned"`
}

type clipseFile struct {
	ClipboardHistory []clipseItem `json:"clipboardHistory"`
}

type clipseItem struct {
	Value    string `json:"value"`
	Recorded string `json:"recorded"`
	FilePath string `json:"filePath"`
	Pinned   bool   `json:"pinned"`
}

var cliphistImgRe = regexp.MustCompile(`^\[\[\s*binary data\s+([^\]]+)\s*\]\]$`)
var clipseDimRe = regexp.MustCompile(`^(\d+x\d+)\s+`)

func DetectBackend(pref string) string {
	switch pref {
	case "clipse", "cliphist":
		return pref
	}
	if _, err := os.Stat(clipseHistoryPath()); err == nil {
		return "clipse"
	}
	if _, err := exec.LookPath("cliphist"); err == nil {
		return "cliphist"
	}
	if _, err := exec.LookPath("clipse"); err == nil {
		return "clipse"
	}
	return "none"
}

func clipseHistoryPath() string {
	if xdg := os.Getenv("XDG_CONFIG_HOME"); xdg != "" {
		return filepath.Join(xdg, "clipse", "clipboard_history.json")
	}
	home, _ := os.UserHomeDir()
	return filepath.Join(home, ".config", "clipse", "clipboard_history.json")
}

func List(pref, query string, limit int) ([]Entry, error) {
	if limit <= 0 {
		limit = 30
	}
	backend := DetectBackend(pref)
	switch backend {
	case "clipse":
		return listClipse(clipseHistoryPath(), query, limit)
	case "cliphist":
		return listCliphist(query, limit)
	default:
		return []Entry{}, nil
	}
}

func listClipse(path, query string, limit int) ([]Entry, error) {
	data, err := os.ReadFile(path)
	if err != nil {
		if errors.Is(err, os.ErrNotExist) {
			return []Entry{}, nil
		}
		return nil, err
	}
	var doc clipseFile
	if err := json.Unmarshal(data, &doc); err != nil {
		return nil, err
	}

	q := strings.ToLower(strings.TrimSpace(query))
	out := make([]Entry, 0, min(limit, len(doc.ClipboardHistory)))

	for i, item := range doc.ClipboardHistory {
		isImg := item.FilePath != "" && item.FilePath != "null"
		id := item.Recorded
		if id == "" {
			id = fmt.Sprintf("idx-%d", i)
		}

		var entry Entry
		if isImg {
			ext := strings.TrimPrefix(strings.ToLower(filepath.Ext(item.FilePath)), ".")
			if ext == "" {
				ext = "img"
			}
			dims := ""
			if m := clipseDimRe.FindStringSubmatch(item.Value); len(m) == 2 {
				dims = m[1]
			}
			sizeStr := formatFileSize(item.FilePath)
			metaParts := []string{ext}
			if dims != "" {
				metaParts = append(metaParts, dims)
			}
			if sizeStr != "" {
				metaParts = append(metaParts, sizeStr)
			}
			meta := strings.Join(metaParts, " · ")

			if q != "" && !strings.Contains("image "+strings.ToLower(meta)+" "+strings.ToLower(item.Value), q) {
				continue
			}

			entry = Entry{
				ID:        id,
				Backend:   "clipse",
				Kind:      "image",
				Preview:   "Image",
				Meta:      meta,
				ImagePath: "file://" + item.FilePath,
				Pinned:    item.Pinned,
			}
		} else {
			clean := compactText(item.Value)
			if clean == "" {
				continue
			}
			if q != "" && !strings.Contains(strings.ToLower(item.Value), q) {
				continue
			}
			entry = Entry{
				ID:      id,
				Backend: "clipse",
				Kind:    "text",
				Preview: clean,
				Pinned:  item.Pinned,
			}
		}

		out = append(out, entry)
		if len(out) >= limit {
			break
		}
	}
	return out, nil
}

func listCliphist(query string, limit int) ([]Entry, error) {
	raw, err := exec.Command("cliphist", "list").Output()
	if err != nil {
		return []Entry{}, nil
	}

	q := strings.ToLower(strings.TrimSpace(query))
	lines := strings.Split(strings.TrimSpace(string(raw)), "\n")
	thumbDir := filepath.Join(os.TempDir(), "nihira-shell-clip")
	_ = os.MkdirAll(thumbDir, 0o700)

	out := make([]Entry, 0, min(limit, len(lines)))
	for _, line := range lines {
		if line == "" {
			continue
		}
		tab := strings.IndexByte(line, '\t')
		if tab <= 0 {
			continue
		}
		id := line[:tab]
		val := strings.TrimSpace(line[tab+1:])

		if m := cliphistImgRe.FindStringSubmatch(val); len(m) == 2 {
			meta := formatCliphistMeta(m[1])
			if q != "" && !strings.Contains("image "+strings.ToLower(meta), q) {
				continue
			}
			thumbPath := filepath.Join(thumbDir, id+".png")
			if _, err := os.Stat(thumbPath); errors.Is(err, os.ErrNotExist) {
				if decoded, derr := exec.Command("cliphist", "decode", id).Output(); derr == nil && len(decoded) > 0 {
					_ = os.WriteFile(thumbPath, decoded, 0o600)
				}
			}
			out = append(out, Entry{
				ID:        id,
				Backend:   "cliphist",
				Kind:      "image",
				Preview:   "Image",
				Meta:      meta,
				ImagePath: "file://" + thumbPath,
			})
		} else {
			if q != "" && !strings.Contains(strings.ToLower(val), q) {
				continue
			}
			out = append(out, Entry{
				ID:      id,
				Backend: "cliphist",
				Kind:    "text",
				Preview: compactText(val),
			})
		}
		if len(out) >= limit {
			break
		}
	}
	return out, nil
}

func Select(backend, id string) error {
	switch backend {
	case "clipse":
		return selectClipse(clipseHistoryPath(), id)
	case "cliphist":
		decoded, err := exec.Command("cliphist", "decode", id).Output()
		if err != nil {
			return err
		}
		return copyBytes(decoded, "")
	default:
		return fmt.Errorf("unsupported clipboard backend %q", backend)
	}
}

func selectClipse(path, id string) error {
	data, err := os.ReadFile(path)
	if err != nil {
		return err
	}
	var doc clipseFile
	if err := json.Unmarshal(data, &doc); err != nil {
		return err
	}
	for i, item := range doc.ClipboardHistory {
		curID := item.Recorded
		if curID == "" {
			curID = fmt.Sprintf("idx-%d", i)
		}
		if curID != id {
			continue
		}
		if item.FilePath != "" && item.FilePath != "null" {
			imgBytes, err := os.ReadFile(item.FilePath)
			if err != nil {
				return err
			}
			mime := "image/png"
			ext := strings.ToLower(filepath.Ext(item.FilePath))
			if ext == ".jpg" || ext == ".jpeg" {
				mime = "image/jpeg"
			} else if ext == ".webp" {
				mime = "image/webp"
			}
			return copyBytes(imgBytes, mime)
		}
		return CopyText(item.Value)
	}
	return fmt.Errorf("clipboard entry %q not found", id)
}

func Delete(backend, id string) error {
	switch backend {
	case "clipse":
		return deleteClipse(clipseHistoryPath(), id)
	case "cliphist":
		cmd := exec.Command("cliphist", "delete")
		cmd.Stdin = strings.NewReader(id + "\t\n")
		return cmd.Run()
	default:
		return fmt.Errorf("unsupported clipboard backend %q", backend)
	}
}

func deleteClipse(path, id string) error {
	data, err := os.ReadFile(path)
	if err != nil {
		return err
	}
	var doc clipseFile
	if err := json.Unmarshal(data, &doc); err != nil {
		return err
	}
	next := make([]clipseItem, 0, len(doc.ClipboardHistory))
	for i, item := range doc.ClipboardHistory {
		curID := item.Recorded
		if curID == "" {
			curID = fmt.Sprintf("idx-%d", i)
		}
		if curID == id {
			continue
		}
		next = append(next, item)
	}
	doc.ClipboardHistory = next
	payload, err := json.MarshalIndent(doc, "", "  ")
	if err != nil {
		return err
	}
	tmp, err := os.CreateTemp(filepath.Dir(path), ".clipse-*.tmp")
	if err != nil {
		return err
	}
	tmpName := tmp.Name()
	if _, err := tmp.Write(payload); err != nil {
		_ = tmp.Close()
		_ = os.Remove(tmpName)
		return err
	}
	_ = tmp.Close()
	return os.Rename(tmpName, path)
}

func CopyText(text string) error {
	return copyBytes([]byte(text), "")
}

func copyBytes(data []byte, mime string) error {
	args := []string{}
	if mime != "" {
		args = append(args, "--type", mime)
	}
	cmd := exec.Command("wl-copy", args...)
	cmd.Stdin = bytes.NewReader(data)
	return cmd.Run()
}

func compactText(s string) string {
	s = strings.ReplaceAll(s, "\r\n", " ")
	s = strings.ReplaceAll(s, "\n", " ")
	s = strings.ReplaceAll(s, "\t", " ")
	s = strings.TrimSpace(s)
	if len(s) > 140 {
		return s[:139] + "…"
	}
	return s
}

func formatFileSize(p string) string {
	st, err := os.Stat(p)
	if err != nil {
		return ""
	}
	sz := st.Size()
	if sz < 1024 {
		return fmt.Sprintf("%d B", sz)
	}
	if sz < 1024*1024 {
		return fmt.Sprintf("%d KiB", sz/1024)
	}
	return fmt.Sprintf("%.1f MiB", float64(sz)/(1024*1024))
}

func formatCliphistMeta(raw string) string {
	fields := strings.Fields(raw)
	// Typically: "781 KiB png 2560x1440" -> "png · 2560x1440 · 781 KiB"
	if len(fields) >= 4 {
		return fmt.Sprintf("%s · %s · %s %s", fields[2], fields[3], fields[0], fields[1])
	}
	return strings.Join(fields, " · ")
}
