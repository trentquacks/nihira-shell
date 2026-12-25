package clip

import (
	"bytes"
	"context"
	"encoding/binary"
	"encoding/json"
	"fmt"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"sync"
	"syscall"
	"time"
)

// IsSensitiveState reports whether wl-clipboard's CLIPBOARD_STATE indicates an empty or sensitive selection.
func IsSensitiveState(clipState string) bool {
	switch strings.ToLower(strings.TrimSpace(clipState)) {
	case "sensitive", "nil", "clear":
		return true
	default:
		return false
	}
}

// SelectMime chooses the best MIME type from the list offered by the Wayland clipboard.
// Returns sensitive=true if any password-manager hint MIME is present.
func SelectMime(offered []string) (textMime string, imageMime string, sensitive bool) {
	seen := make(map[string]string, len(offered))
	for _, raw := range offered {
		m := strings.TrimSpace(raw)
		if m == "" {
			continue
		}
		low := strings.ToLower(m)
		if strings.Contains(low, "passwordmanagerhint") || low == "x-kde-passwordmanagerhint" {
			return "", "", true
		}
		if _, exists := seen[low]; !exists {
			seen[low] = m
		}
	}

	textPrefs := []string{
		"text/plain;charset=utf-8",
		"text/plain",
		"utf8_string",
		"text",
		"string",
	}
	for _, pref := range textPrefs {
		if orig, ok := seen[pref]; ok {
			textMime = orig
			break
		}
	}

	imgPrefs := []string{
		"image/png",
		"image/webp",
		"image/jpeg",
		"image/jpg",
	}
	for _, pref := range imgPrefs {
		if orig, ok := seen[pref]; ok {
			imageMime = orig
			break
		}
	}
	return textMime, imageMime, false
}

// Ingest inspects the current Wayland clipboard selection via wl-paste and stores it in store.
func Ingest(ctx context.Context, store *Store, clipState string) (bool, error) {
	if IsSensitiveState(clipState) {
		return false, nil
	}

	typesCtx, cancelTypes := context.WithTimeout(ctx, 1500*time.Millisecond)
	defer cancelTypes()
	out, err := exec.CommandContext(typesCtx, "wl-paste", "--list-types").Output()
	if err != nil {
		return false, nil
	}

	offered := strings.Split(string(out), "\n")
	textMime, imgMime, sensitive := SelectMime(offered)
	if sensitive {
		return false, nil
	}

	if textMime != "" {
		data, ok := pasteLimited(ctx, textMime, MaxTextBytes+1)
		if ok && len(data) <= MaxTextBytes && strings.TrimSpace(string(data)) != "" {
			return store.StoreText(string(data))
		}
	}

	if imgMime != "" {
		data, ok := pasteLimited(ctx, imgMime, MaxImageBytes+1)
		if ok && len(data) > 0 && len(data) <= MaxImageBytes {
			return store.StoreImage(data, imgMime)
		}
	}

	return false, nil
}

func pasteLimited(ctx context.Context, mime string, limit int64) ([]byte, bool) {
	pCtx, cancel := context.WithTimeout(ctx, 3*time.Second)
	defer cancel()

	cmd := exec.CommandContext(pCtx, "wl-paste", "--no-newline", "--type", mime)
	stdout, err := cmd.StdoutPipe()
	if err != nil {
		return nil, false
	}
	if err := cmd.Start(); err != nil {
		return nil, false
	}
	data, readErr := io.ReadAll(io.LimitReader(stdout, limit))
	_ = stdout.Close()
	waitErr := cmd.Wait()
	if readErr != nil || waitErr != nil {
		return nil, false
	}
	return data, true
}

// Watch runs the built-in clipboard daemon:
//  1. Emits an initial JSON snapshot of clipboard entries to out.
//  2. Watches store.Dir() via Linux kernel inotify (0% idle CPU) to emit fresh JSON snapshots
//     whenever history.json is updated by ingest, delete, pin, or clear.
//  3. Supervises `wl-paste --watch <selfExe> clip ingest` with Pdeathsig=SIGTERM so no orphan
//     wl-paste process ever survives if nihira-shell stops or reloads.
func Watch(ctx context.Context, store *Store, limit int, out io.Writer) error {
	if err := store.ensureDirs(); err != nil {
		return err
	}

	// Single-instance watcher lock (non-blocking) to avoid duplicate wl-paste listeners on reload races.
	watchLock, err := os.OpenFile(filepath.Join(store.Dir(), "watch.lock"), os.O_CREATE|os.O_RDWR, 0o600)
	if err != nil {
		return err
	}
	defer watchLock.Close()

	// Brief retry window in case a previous instance is shutting down during `qs` reload
	locked := false
	for i := 0; i < 15; i++ {
		if err := syscall.Flock(int(watchLock.Fd()), syscall.LOCK_EX|syscall.LOCK_NB); err == nil {
			locked = true
			break
		}
		select {
		case <-ctx.Done():
			return nil
		case <-time.After(100 * time.Millisecond):
		}
	}
	if !locked {
		return fmt.Errorf("clipboard watcher already running")
	}
	defer func() { _ = syscall.Flock(int(watchLock.Fd()), syscall.LOCK_UN) }()

	var writeMu sync.Mutex
	var lastPayload []byte
	emitSnapshot := func(force bool) error {
		entries, err := store.List("", limit)
		if err != nil {
			return nil
		}
		b, err := json.Marshal(entries)
		if err != nil {
			return nil
		}
		writeMu.Lock()
		defer writeMu.Unlock()
		if !force && bytes.Equal(b, lastPayload) {
			return nil
		}
		lastPayload = b
		if _, err := out.Write(append(b, '\n')); err != nil {
			return err
		}
		return nil
	}

	// Emit warm initial snapshot immediately so ClipboardService.qml is ready before user opens UI.
	if err := emitSnapshot(true); err != nil {
		return err
	}

	// Start kernel inotify watcher on store.Dir() for atomic history.json updates.
	watchCtx, cancel := context.WithCancel(ctx)
	defer cancel()

	errCh := make(chan error, 1)
	var wg sync.WaitGroup
	wg.Add(1)
	go func() {
		defer wg.Done()
		if err := watchHistoryInotify(watchCtx, store.Dir(), func() {
			if werr := emitSnapshot(false); werr != nil {
				select {
				case errCh <- werr:
				default:
				}
				cancel()
			}
		}); err != nil {
			select {
			case errCh <- err:
			default:
			}
		}
	}()

	// Supervise wl-paste --watch <selfExe> clip ingest if wl-paste is installed.
	if wlPaste, lookErr := exec.LookPath("wl-paste"); lookErr == nil {
		selfExe, exeErr := os.Executable()
		if exeErr != nil {
			selfExe = "nihira-shell"
		}
		wg.Add(1)
		go func() {
			defer wg.Done()
			superviseWlPaste(watchCtx, wlPaste, selfExe, store.Dir(), store.maxItems)
		}()
	}

	select {
	case <-ctx.Done():
		cancel()
	case err := <-errCh:
		cancel()
		wg.Wait()
		return err
	}
	wg.Wait()
	return nil
}

func superviseWlPaste(ctx context.Context, wlPaste, selfExe, storeDir string, maxItems int) {
	for {
		if ctx.Err() != nil {
			return
		}
		cmd := exec.CommandContext(ctx, wlPaste, "--watch", selfExe, "clip", "ingest",
			"--dir", storeDir, "--max-items", fmt.Sprintf("%d", maxItems))
		cmd.Stdout = io.Discard
		cmd.Stderr = io.Discard
		cmd.SysProcAttr = &syscall.SysProcAttr{Pdeathsig: syscall.SIGTERM}

		if err := cmd.Start(); err == nil {
			_ = cmd.Wait()
		}
		if ctx.Err() != nil {
			return
		}
		select {
		case <-ctx.Done():
			return
		case <-time.After(1 * time.Second):
		}
	}
}

func watchHistoryInotify(ctx context.Context, dir string, onChange func()) error {
	fd, err := syscall.InotifyInit1(syscall.IN_CLOEXEC | syscall.IN_NONBLOCK)
	if err != nil {
		return err
	}
	file := os.NewFile(uintptr(fd), "inotify-clip")
	defer file.Close()

	// Unblock file.Read immediately when ctx is cancelled.
	stopClose := context.AfterFunc(ctx, func() {
		_ = file.SetReadDeadline(time.Now())
	})
	defer stopClose()

	if _, err := syscall.InotifyAddWatch(fd, dir, syscall.IN_MOVED_TO|syscall.IN_CLOSE_WRITE|syscall.IN_DELETE); err != nil {
		return err
	}

	buf := make([]byte, 4096)
	const headerSize = syscall.SizeofInotifyEvent // 16 bytes (wd:4, mask:4, cookie:4, len:4)

	for {
		n, err := file.Read(buf)
		if err != nil {
			if ctx.Err() != nil {
				return nil
			}
			return err
		}
		historyTouched := false
		offset := 0
		for offset+headerSize <= n {
			nameLen := int(binary.LittleEndian.Uint32(buf[offset+12 : offset+16]))
			nameStart := offset + headerSize
			nameEnd := nameStart + nameLen
			if nameEnd > n {
				break
			}
			if nameLen > 0 {
				name := string(bytes.TrimRight(buf[nameStart:nameEnd], "\x00"))
				if name == "history.json" {
					historyTouched = true
				}
			}
			offset = nameEnd
		}
		if historyTouched {
			onChange()
		}
	}
}
