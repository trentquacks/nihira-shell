package clip

import (
	"bytes"
	"crypto/sha256"
	"encoding/binary"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"image"
	_ "image/jpeg"
	_ "image/png"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"syscall"
	"time"
	"unicode/utf8"
)

const (
	DefaultMaxItems = 100
	MinMaxItems     = 20
	MaxMaxItems     = 500
	MaxImageBytes   = 10 * 1024 * 1024 // 10 MiB cap per image
	MaxTextBytes    = 512 * 1024       // 512 KiB cap per text snippet
)

// Entry is the UI-ready clipboard item serialized to QML ClipboardService.
type Entry struct {
	ID        string `json:"id"`
	Kind      string `json:"kind"` // "text" | "image"
	Preview   string `json:"preview"`
	Content   string `json:"content"`
	Meta      string `json:"meta"`
	IsCode    bool   `json:"isCode"`
	IsURL     bool   `json:"isUrl"`
	ImagePath string `json:"imagePath"`
	Pinned    bool   `json:"pinned"`
}

type historyFile struct {
	Version int          `json:"version"`
	Items   []storedItem `json:"items"`
}

type storedItem struct {
	ID         string `json:"id"`
	Hash       string `json:"hash"`
	Kind       string `json:"kind"` // "text" | "image"
	Text       string `json:"text,omitempty"`
	ImageFile  string `json:"imageFile,omitempty"`
	Mime       string `json:"mime,omitempty"`
	Width      int    `json:"width,omitempty"`
	Height     int    `json:"height,omitempty"`
	SizeBytes  int64  `json:"sizeBytes,omitempty"`
	RecordedAt string `json:"recordedAt"`
	Pinned     bool   `json:"pinned,omitempty"`
}

// Store manages the built-in XDG clipboard history under ~/.local/state/nihira-shell/clipboard.
type Store struct {
	dir      string
	maxItems int
}

// DefaultDir returns the XDG state directory for clipboard history.
func DefaultDir() string {
	if xdg := strings.TrimSpace(os.Getenv("XDG_STATE_HOME")); xdg != "" {
		return filepath.Join(xdg, "nihira-shell", "clipboard")
	}
	home, _ := os.UserHomeDir()
	return filepath.Join(home, ".local", "state", "nihira-shell", "clipboard")
}

// NewStore creates a clipboard Store using dir (or DefaultDir if empty) and clamped maxItems.
func NewStore(dir string, maxItems int) *Store {
	if strings.TrimSpace(dir) == "" {
		dir = DefaultDir()
	}
	if maxItems <= 0 {
		maxItems = DefaultMaxItems
	}
	if maxItems < MinMaxItems {
		maxItems = MinMaxItems
	}
	if maxItems > MaxMaxItems {
		maxItems = MaxMaxItems
	}
	return &Store{dir: dir, maxItems: maxItems}
}

func (s *Store) Dir() string         { return s.dir }
func (s *Store) HistoryPath() string { return filepath.Join(s.dir, "history.json") }
func (s *Store) ImagesDir() string   { return filepath.Join(s.dir, "images") }
func (s *Store) LockPath() string    { return filepath.Join(s.dir, ".lock") }

func (s *Store) ensureDirs() error {
	if err := os.MkdirAll(s.dir, 0o700); err != nil {
		return err
	}
	return os.MkdirAll(s.ImagesDir(), 0o700)
}

func (s *Store) withLock(fn func() error) error {
	if err := s.ensureDirs(); err != nil {
		return err
	}
	f, err := os.OpenFile(s.LockPath(), os.O_CREATE|os.O_RDWR, 0o600)
	if err != nil {
		return err
	}
	defer f.Close()

	if err := syscall.Flock(int(f.Fd()), syscall.LOCK_EX); err != nil {
		return err
	}
	defer func() { _ = syscall.Flock(int(f.Fd()), syscall.LOCK_UN) }()

	return fn()
}

func (s *Store) loadUnlocked() (historyFile, error) {
	doc := historyFile{Version: 1, Items: []storedItem{}}
	data, err := os.ReadFile(s.HistoryPath())
	if err != nil {
		if errors.Is(err, os.ErrNotExist) {
			return doc, nil
		}
		return doc, err
	}
	if len(bytes.TrimSpace(data)) == 0 {
		return doc, nil
	}
	if err := json.Unmarshal(data, &doc); err != nil {
		// Corrupted file fallback: start fresh rather than wedging clipboard forever
		return historyFile{Version: 1, Items: []storedItem{}}, nil
	}
	if doc.Version < 1 {
		doc.Version = 1
	}
	if doc.Items == nil {
		doc.Items = []storedItem{}
	}
	return doc, nil
}

func (s *Store) saveUnlocked(doc historyFile) error {
	doc.Version = 1
	payload, err := json.MarshalIndent(doc, "", "  ")
	if err != nil {
		return err
	}
	payload = append(payload, '\n')
	return writeFileAtomic(s.HistoryPath(), payload, 0o600)
}

// StoreText adds or bumps a UTF-8 text entry. Returns changed=false if it is a no-op or rejected.
func (s *Store) StoreText(text string) (bool, error) {
	if len(text) == 0 || len(text) > MaxTextBytes || !utf8.ValidString(text) {
		return false, nil
	}
	if strings.TrimSpace(text) == "" {
		return false, nil
	}

	hash := sha256Hex([]byte(text))
	now := time.Now().UTC().Format(time.RFC3339Nano)
	changed := false

	err := s.withLock(func() error {
		doc, err := s.loadUnlocked()
		if err != nil {
			return err
		}
		if idx := findByHash(doc.Items, hash); idx >= 0 {
			existing := doc.Items[idx]
			targetIdx := targetTopIndex(doc.Items, existing.Pinned)
			if idx == targetIdx {
				return nil // Already at the top of its section -> no-op
			}
			existing.RecordedAt = now
			doc.Items = moveToIndex(doc.Items, idx, targetIdx, existing)
			changed = true
			return s.saveUnlocked(doc)
		}

		item := storedItem{
			ID:         hash[:16],
			Hash:       hash,
			Kind:       "text",
			Text:       text,
			SizeBytes:  int64(len(text)),
			RecordedAt: now,
		}
		doc.Items = insertAtIndex(doc.Items, targetTopIndex(doc.Items, false), item)
		evicted := s.evictUnlocked(&doc)
		if err := s.saveUnlocked(doc); err != nil {
			return err
		}
		if evicted {
			s.pruneOrphansUnlocked(doc.Items)
		}
		changed = true
		return nil
	})
	return changed, err
}

// StoreImage adds or bumps an image entry (PNG, JPEG, WebP). Returns changed=false if rejected or no-op.
func (s *Store) StoreImage(data []byte, mime string) (bool, error) {
	if len(data) == 0 || len(data) > MaxImageBytes {
		return false, nil
	}
	normMime, ext, ok := normalizeImageMime(mime)
	if !ok {
		return false, nil
	}

	hash := sha256Hex(data)
	id := hash[:16]
	filename := id + ext
	w, h := decodeImageDimensions(data, normMime)
	now := time.Now().UTC().Format(time.RFC3339Nano)
	changed := false

	err := s.withLock(func() error {
		doc, err := s.loadUnlocked()
		if err != nil {
			return err
		}
		imgPath := filepath.Join(s.ImagesDir(), filename)
		if _, statErr := os.Stat(imgPath); errors.Is(statErr, os.ErrNotExist) {
			if err := writeFileAtomic(imgPath, data, 0o600); err != nil {
				return err
			}
		}

		if idx := findByHash(doc.Items, hash); idx >= 0 {
			existing := doc.Items[idx]
			existing.ImageFile = filename
			existing.Mime = normMime
			existing.SizeBytes = int64(len(data))
			if w > 0 && h > 0 {
				existing.Width = w
				existing.Height = h
			}
			targetIdx := targetTopIndex(doc.Items, existing.Pinned)
			if idx == targetIdx {
				return nil // Already at the top of its section -> no-op
			}
			existing.RecordedAt = now
			doc.Items = moveToIndex(doc.Items, idx, targetIdx, existing)
			changed = true
			return s.saveUnlocked(doc)
		}

		item := storedItem{
			ID:         id,
			Hash:       hash,
			Kind:       "image",
			ImageFile:  filename,
			Mime:       normMime,
			Width:      w,
			Height:     h,
			SizeBytes:  int64(len(data)),
			RecordedAt: now,
		}
		doc.Items = insertAtIndex(doc.Items, targetTopIndex(doc.Items, false), item)
		evicted := s.evictUnlocked(&doc)
		if err := s.saveUnlocked(doc); err != nil {
			return err
		}
		if evicted {
			s.pruneOrphansUnlocked(doc.Items)
		}
		changed = true
		return nil
	})
	return changed, err
}

// List returns UI-ready entries filtered by query (case-insensitive) up to limit.
func (s *Store) List(query string, limit int) ([]Entry, error) {
	if limit <= 0 {
		limit = s.maxItems
	}
	var doc historyFile
	data, err := os.ReadFile(s.HistoryPath())
	if err != nil {
		if errors.Is(err, os.ErrNotExist) {
			return []Entry{}, nil
		}
		return nil, err
	}
	if len(bytes.TrimSpace(data)) == 0 {
		return []Entry{}, nil
	}
	if err := json.Unmarshal(data, &doc); err != nil {
		return []Entry{}, nil
	}

	q := strings.ToLower(strings.TrimSpace(query))
	out := make([]Entry, 0, min(limit, len(doc.Items)))
	for _, item := range doc.Items {
		entry, ok := s.itemToEntry(item, q)
		if !ok {
			continue
		}
		out = append(out, entry)
		if len(out) >= limit {
			break
		}
	}
	return out, nil
}

func (s *Store) itemToEntry(item storedItem, queryLower string) (Entry, bool) {
	if item.Kind == "image" {
		if item.ImageFile == "" {
			return Entry{}, false
		}
		fullPath := filepath.Join(s.ImagesDir(), item.ImageFile)
		st, err := os.Stat(fullPath)
		if err != nil {
			return Entry{}, false
		}
		sz := item.SizeBytes
		if sz <= 0 {
			sz = st.Size()
		}
		meta := formatImageMeta(item.Mime, item.ImageFile, item.Width, item.Height, sz)
		if queryLower != "" && !strings.Contains("image screenshot "+strings.ToLower(meta), queryLower) {
			return Entry{}, false
		}
		return Entry{
			ID:        item.ID,
			Kind:      "image",
			Preview:   "Image",
			Meta:      meta,
			ImagePath: "file://" + fullPath,
			Pinned:    item.Pinned,
		}, true
	}

	clean := compactText(item.Text)
	if clean == "" {
		return Entry{}, false
	}
	if queryLower != "" && !strings.Contains(strings.ToLower(item.Text), queryLower) {
		return Entry{}, false
	}
	isURL := looksLikeURL(item.Text)
	isCode := !isURL && looksLikeCode(item.Text)
	return Entry{
		ID:      item.ID,
		Kind:    "text",
		Preview: clean,
		Content: trimContentForPreview(item.Text),
		Meta:    formatTextMeta(item.Text, isURL, isCode),
		IsCode:  isCode,
		IsURL:   isURL,
		Pinned:  item.Pinned,
	}, true
}

// Select writes the stored entry back to the Wayland clipboard via wl-copy.
func (s *Store) Select(id string) error {
	var target *storedItem
	data, err := os.ReadFile(s.HistoryPath())
	if err != nil {
		return err
	}
	var doc historyFile
	if err := json.Unmarshal(data, &doc); err != nil {
		return err
	}
	for i := range doc.Items {
		if doc.Items[i].ID == id {
			it := doc.Items[i]
			target = &it
			break
		}
	}
	if target == nil {
		return fmt.Errorf("clipboard entry %q not found", id)
	}
	if target.Kind == "image" {
		imgPath := filepath.Join(s.ImagesDir(), target.ImageFile)
		imgBytes, err := os.ReadFile(imgPath)
		if err != nil {
			return err
		}
		mime := target.Mime
		if mime == "" {
			mime = "image/png"
		}
		return copyBytes(imgBytes, mime)
	}
	return CopyText(target.Text)
}

// Delete removes a single entry by ID and deletes its image file if applicable.
func (s *Store) Delete(id string) (bool, error) {
	removed := false
	err := s.withLock(func() error {
		doc, err := s.loadUnlocked()
		if err != nil {
			return err
		}
		next := make([]storedItem, 0, len(doc.Items))
		var removedImg string
		for _, it := range doc.Items {
			if it.ID == id {
				removed = true
				if it.Kind == "image" && it.ImageFile != "" {
					removedImg = it.ImageFile
				}
				continue
			}
			next = append(next, it)
		}
		if !removed {
			return nil
		}
		doc.Items = next
		if err := s.saveUnlocked(doc); err != nil {
			return err
		}
		if removedImg != "" && !imageStillReferenced(doc.Items, removedImg) {
			_ = os.Remove(filepath.Join(s.ImagesDir(), removedImg))
		}
		return nil
	})
	return removed, err
}

// TogglePin flips the pinned state of id and re-orders pinned items to the top.
func (s *Store) TogglePin(id string) (bool, error) {
	nowPinned := false
	err := s.withLock(func() error {
		doc, err := s.loadUnlocked()
		if err != nil {
			return err
		}
		idx := -1
		for i := range doc.Items {
			if doc.Items[i].ID == id {
				idx = i
				break
			}
		}
		if idx < 0 {
			return fmt.Errorf("clipboard entry %q not found", id)
		}
		it := doc.Items[idx]
		it.Pinned = !it.Pinned
		nowPinned = it.Pinned

		// Remove from old position and insert at top of pinned (or top of unpinned) section
		rest := append(append([]storedItem{}, doc.Items[:idx]...), doc.Items[idx+1:]...)
		insertAt := 0
		if !it.Pinned {
			insertAt = countPinned(rest)
		}
		doc.Items = insertAtIndex(rest, insertAt, it)
		return s.saveUnlocked(doc)
	})
	return nowPinned, err
}

// Clear removes all unpinned entries (or all entries if includePinned is true) and prunes orphan images.
func (s *Store) Clear(includePinned bool) (int, error) {
	removed := 0
	err := s.withLock(func() error {
		doc, err := s.loadUnlocked()
		if err != nil {
			return err
		}
		next := make([]storedItem, 0, len(doc.Items))
		for _, it := range doc.Items {
			if !includePinned && it.Pinned {
				next = append(next, it)
				continue
			}
			removed++
		}
		if removed == 0 {
			s.pruneOrphansUnlocked(doc.Items)
			return nil
		}
		doc.Items = next
		if err := s.saveUnlocked(doc); err != nil {
			return err
		}
		s.pruneOrphansUnlocked(doc.Items)
		return nil
	})
	return removed, err
}

func (s *Store) evictUnlocked(doc *historyFile) bool {
	if len(doc.Items) <= s.maxItems {
		return false
	}
	evicted := false
	// Drop oldest unpinned items from the end first; pinned items are protected from auto-eviction
	for i := len(doc.Items) - 1; i >= 0 && len(doc.Items) > s.maxItems; i-- {
		if doc.Items[i].Pinned {
			continue
		}
		doc.Items = append(doc.Items[:i], doc.Items[i+1:]...)
		evicted = true
	}
	return evicted
}

func (s *Store) pruneOrphansUnlocked(items []storedItem) {
	keep := make(map[string]struct{}, len(items))
	for _, it := range items {
		if it.Kind == "image" && it.ImageFile != "" {
			keep[it.ImageFile] = struct{}{}
		}
	}
	entries, err := os.ReadDir(s.ImagesDir())
	if err != nil {
		return
	}
	for _, e := range entries {
		if e.IsDir() {
			continue
		}
		name := e.Name()
		if strings.HasPrefix(name, ".nihira-") {
			continue
		}
		if _, ok := keep[name]; !ok {
			_ = os.Remove(filepath.Join(s.ImagesDir(), name))
		}
	}
}

// CopyText copies UTF-8 text to the Wayland clipboard via wl-copy.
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
	// Keep Stdout/Stderr nil (/dev/null) so Go never blocks on wl-copy's forked background server.
	cmd.Stdout = nil
	cmd.Stderr = nil
	return cmd.Run()
}

func writeFileAtomic(path string, payload []byte, perm os.FileMode) error {
	dir := filepath.Dir(path)
	if err := os.MkdirAll(dir, 0o700); err != nil {
		return err
	}
	tmp, err := os.CreateTemp(dir, ".nihira-clip-*.tmp")
	if err != nil {
		return err
	}
	tmpName := tmp.Name()
	cleanup := true
	defer func() {
		if cleanup {
			_ = os.Remove(tmpName)
		}
	}()
	if _, err := tmp.Write(payload); err != nil {
		_ = tmp.Close()
		return err
	}
	if err := tmp.Sync(); err != nil {
		_ = tmp.Close()
		return err
	}
	if err := tmp.Close(); err != nil {
		return err
	}
	if err := os.Chmod(tmpName, perm); err != nil {
		return err
	}
	if err := os.Rename(tmpName, path); err != nil {
		return err
	}
	cleanup = false
	return nil
}

func sha256Hex(b []byte) string {
	sum := sha256.Sum256(b)
	return hex.EncodeToString(sum[:])
}

func findByHash(items []storedItem, hash string) int {
	for i := range items {
		if items[i].Hash == hash {
			return i
		}
	}
	return -1
}

func countPinned(items []storedItem) int {
	n := 0
	for i := range items {
		if items[i].Pinned {
			n++
		}
	}
	return n
}

func targetTopIndex(items []storedItem, pinned bool) int {
	if pinned {
		return 0
	}
	return countPinned(items)
}

func insertAtIndex(items []storedItem, idx int, item storedItem) []storedItem {
	if idx < 0 {
		idx = 0
	}
	if idx > len(items) {
		idx = len(items)
	}
	out := make([]storedItem, 0, len(items)+1)
	out = append(out, items[:idx]...)
	out = append(out, item)
	out = append(out, items[idx:]...)
	return out
}

func moveToIndex(items []storedItem, fromIdx, toIdx int, updated storedItem) []storedItem {
	rest := make([]storedItem, 0, len(items)-1)
	rest = append(rest, items[:fromIdx]...)
	rest = append(rest, items[fromIdx+1:]...)
	if toIdx > len(rest) {
		toIdx = len(rest)
	}
	return insertAtIndex(rest, toIdx, updated)
}

func imageStillReferenced(items []storedItem, filename string) bool {
	for _, it := range items {
		if it.Kind == "image" && it.ImageFile == filename {
			return true
		}
	}
	return false
}

func normalizeImageMime(mime string) (norm string, ext string, ok bool) {
	m := strings.ToLower(strings.TrimSpace(strings.Split(mime, ";")[0]))
	switch m {
	case "image/png":
		return "image/png", ".png", true
	case "image/jpeg", "image/jpg":
		return "image/jpeg", ".jpg", true
	case "image/webp":
		return "image/webp", ".webp", true
	default:
		return "", "", false
	}
}

// decodeImageDimensions reads width & height from header bytes only (PNG, JPEG, WebP).
func decodeImageDimensions(data []byte, mime string) (int, int) {
	if mime == "image/webp" {
		return decodeWebPDimensions(data)
	}
	cfg, _, err := image.DecodeConfig(bytes.NewReader(data))
	if err != nil {
		return 0, 0
	}
	return cfg.Width, cfg.Height
}

// decodeWebPDimensions parses standard RIFF WebP VP8 / VP8L / VP8X headers with zero external deps.
func decodeWebPDimensions(data []byte) (int, int) {
	if len(data) < 30 || string(data[0:4]) != "RIFF" || string(data[8:12]) != "WEBP" {
		return 0, 0
	}
	chunk := string(data[12:16])
	switch chunk {
	case "VP8X":
		w := 1 + int(data[24]) | (int(data[25]) << 8) | (int(data[26]) << 16)
		h := 1 + int(data[27]) | (int(data[28]) << 8) | (int(data[29]) << 16)
		return w, h
	case "VP8L":
		if data[20] != 0x2f {
			return 0, 0
		}
		bits := binary.LittleEndian.Uint32(data[21:25])
		w := int(bits&0x3fff) + 1
		h := int((bits>>14)&0x3fff) + 1
		return w, h
	case "VP8 ":
		if data[23] != 0x9d || data[24] != 0x01 || data[25] != 0x2a {
			return 0, 0
		}
		w := int(binary.LittleEndian.Uint16(data[26:28]) & 0x3fff)
		h := int(binary.LittleEndian.Uint16(data[28:30]) & 0x3fff)
		return w, h
	}
	return 0, 0
}

func formatImageMeta(mime, filename string, w, h int, sz int64) string {
	ext := strings.TrimPrefix(strings.ToUpper(filepath.Ext(filename)), ".")
	if ext == "" {
		switch mime {
		case "image/jpeg":
			ext = "JPG"
		case "image/webp":
			ext = "WEBP"
		default:
			ext = "PNG"
		}
	}
	parts := []string{ext}
	if w > 0 && h > 0 {
		parts = append(parts, fmt.Sprintf("%dx%d", w, h))
	}
	if sz > 0 {
		parts = append(parts, formatBytes(sz))
	}
	return strings.Join(parts, " · ")
}

func compactText(s string) string {
	s = strings.ReplaceAll(s, "\r\n", " ")
	s = strings.ReplaceAll(s, "\n", " ")
	s = strings.ReplaceAll(s, "\t", " ")
	s = strings.TrimSpace(s)
	runes := []rune(s)
	if len(runes) > 140 {
		return string(runes[:139]) + "…"
	}
	return s
}

func trimContentForPreview(s string) string {
	s = strings.ReplaceAll(s, "\r\n", "\n")
	s = strings.TrimRight(s, "\n ")
	lines := strings.Split(s, "\n")
	if len(lines) > 40 {
		lines = append(lines[:40], "…")
		s = strings.Join(lines, "\n")
	}
	runes := []rune(s)
	if len(runes) > 2400 {
		return string(runes[:2399]) + "…"
	}
	return s
}

func looksLikeURL(s string) bool {
	trimmed := strings.TrimSpace(s)
	if strings.ContainsAny(trimmed, " \n\t") {
		return false
	}
	return strings.HasPrefix(trimmed, "https://") || strings.HasPrefix(trimmed, "http://")
}

func looksLikeCode(s string) bool {
	trimmed := strings.TrimSpace(s)
	if trimmed == "" {
		return false
	}
	if strings.HasPrefix(trimmed, "{") || strings.HasPrefix(trimmed, "[") ||
		strings.HasPrefix(trimmed, "git ") || strings.HasPrefix(trimmed, "sudo ") ||
		strings.HasPrefix(trimmed, "cd ") || strings.HasPrefix(trimmed, "curl ") ||
		strings.HasPrefix(trimmed, "nihira-shell ") || strings.HasPrefix(trimmed, "hyprctl ") ||
		strings.HasPrefix(trimmed, "go ") || strings.HasPrefix(trimmed, "npm ") ||
		strings.HasPrefix(trimmed, "pacman ") || strings.HasPrefix(trimmed, "paru ") ||
		strings.HasPrefix(trimmed, "yay ") || strings.HasPrefix(trimmed, "./") ||
		strings.HasPrefix(trimmed, "~/") || strings.HasPrefix(trimmed, "/") {
		return true
	}
	codeMarkers := []string{"=>", "func ", "const ", "import ", "property ", "function ", "return ", "&&", "||", "==", "!=", "{\n", "}\n"}
	for _, m := range codeMarkers {
		if strings.Contains(trimmed, m) {
			return true
		}
	}
	return false
}

func formatTextMeta(raw string, isURL, isCode bool) string {
	trimmed := strings.TrimSpace(strings.ReplaceAll(raw, "\r\n", "\n"))
	charCount := utf8.RuneCountInString(trimmed)
	if isURL {
		return fmt.Sprintf("URL · %d chars", charCount)
	}
	lines := strings.Count(trimmed, "\n") + 1
	if lines > 1 {
		if isCode {
			return fmt.Sprintf("%d lines · Code", lines)
		}
		return fmt.Sprintf("%d lines · %d chars", lines, charCount)
	}
	if isCode {
		return fmt.Sprintf("Command · %d chars", charCount)
	}
	return fmt.Sprintf("Text · %d chars", charCount)
}

func formatBytes(sz int64) string {
	if sz < 1024 {
		return fmt.Sprintf("%d B", sz)
	}
	if sz < 1024*1024 {
		return fmt.Sprintf("%d KiB", sz/1024)
	}
	return fmt.Sprintf("%.1f MiB", float64(sz)/(1024*1024))
}
