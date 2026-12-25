pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Services.Notifications
import "../core"

Singleton {
    id: root

    // Newest-first array of notification wrapper entries (works for both real DBus & test IPC previews)
    property var items: []
    property var activeToast: null
    property int _nextLocalId: 1
    property date _lastClearedDate: new Date()
    readonly property string lastClearedTime: Qt.formatDateTime(
        _lastClearedDate,
        Config.island.clock24h ? "HH:mm" : "h:mm AP"
    )

    readonly property int count: items.length
    readonly property bool hasUnread: count > 0

    NotificationServer {
        id: server
        keepOnReload: true
        persistenceSupported: true
        bodySupported: true
        bodyMarkupSupported: false
        actionsSupported: true
        imageSupported: true

        onNotification: notif => {
            if (!notif) return
            notif.tracked = true
            root._ingestRealNotification(notif)
        }
    }

    function _formatNow() {
        return Qt.formatDateTime(new Date(), Config.island.clock24h ? "HH:mm" : "h:mm AP")
    }

    function _ingestRealNotification(notif) {
        const acts = []
        let defaultAct = null
        if (notif.actions) {
            for (let i = 0; i < notif.actions.length; i++) {
                const a = notif.actions[i]
                if (!a) continue
                const idStr = String(a.identifier || "").trim()
                const labelStr = String(a.text || "").trim()
                // Freedesktop "default" action (e.g. kitty/Chromium click-to-focus) is not a visible pill button
                if (idStr === "default" && (labelStr === "" || labelStr.toLowerCase() === "default")) {
                    defaultAct = a
                    continue
                }
                acts.push({ text: labelStr || idStr || "Open", actionObj: a })
            }
        }

        const rawImg = notif.image || (notif.hints && (notif.hints["image-path"] || notif.hints["image_path"])) || ""
        const entry = {
            uid: "dbus-" + notif.id + "-" + (_nextLocalId++),
            appName: notif.appName || "Notification",
            appIcon: notif.appIcon || "",
            image: rawImg,
            summary: notif.summary || notif.appName || "Notification",
            body: notif.body || "",
            critical: notif.urgency === NotificationUrgency.Critical,
            time: _formatNow(),
            actions: acts,
            defaultAction: defaultAct,
            raw: notif
        }

        notif.closed.connect(() => {
            entry.raw = null
            root.removeByUid(entry.uid)
        })

        // Normalize expireTimeout (Quickshell uses seconds, some senders pass ms or 0/persistent)
        // Always cap transient toast popup duration so it never gets stuck on screen.
        let timeoutMs = 0
        if (notif.expireTimeout > 0) {
            const rawMs = notif.expireTimeout <= 60
                ? Math.round(notif.expireTimeout * 1000)
                : Math.round(notif.expireTimeout)
            timeoutMs = Math.max(2000, Math.min(12000, rawMs))
        }

        _addEntry(entry, timeoutMs)
    }

    // Allows instant live preview via `nihira-shell ipc notify "Summary" "Body" "App"`
    // even while another notification daemon (like wayle) is temporarily still running.
    function pushPreview(summary, body, appName, critical) {
        const entry = {
            uid: "local-" + (_nextLocalId++),
            appName: appName || "nihira-shell",
            appIcon: "",
            image: "",
            summary: summary || "Test Notification",
            body: body || "",
            critical: !!critical,
            time: _formatNow(),
            actions: [
                { text: "Reply", actionObj: null },
                { text: "Dismiss", actionObj: null }
            ],
            raw: null
        }
        _addEntry(entry, 0)
    }

    function _addEntry(entry, customTimeoutMs) {
        const next = [entry]
        const maxKeep = 25
        for (let i = 0; i < items.length && next.length < maxKeep; i++) {
            next.push(items[i])
        }
        items = next

        // Show popup toast unless Focus/DND is on (critical always breaks through)
        if (!Config.state.dnd || entry.critical) {
            activeToast = entry
            const timeout = customTimeoutMs > 0
                ? customTimeoutMs
                : Math.max(2000, Config.notifications.timeoutMs || 5000)
            IslandState.showNotificationToast(timeout)
        }
    }

    function invokeAction(entry, actionEntry) {
        if (actionEntry && actionEntry.actionObj) {
            actionEntry.actionObj.invoke()
        }
        dismissEntry(entry)
    }

    function _safeDismissRaw(entry) {
        if (!entry || !entry.raw) return
        const rawRef = entry.raw
        entry.raw = null
        try {
            if (rawRef.tracked) {
                rawRef.dismiss()
            }
        } catch (e) {
            // Ignore already-destroyed DBus notification objects
        }
    }

    function dismissEntry(entry) {
        if (!entry) return
        _safeDismissRaw(entry)
        removeByUid(entry.uid)
    }

    function removeByUid(uid) {
        const next = []
        for (let i = 0; i < items.length; i++) {
            if (items[i].uid !== uid) next.push(items[i])
        }
        items = next
        if (activeToast && activeToast.uid === uid) {
            activeToast = null
            if (IslandState.mode === "notification") {
                IslandState.close()
            }
        }
        if (items.length === 0) {
            _lastClearedDate = new Date()
        }
    }

    function clearAll() {
        const snapshot = items.slice()
        items = []
        activeToast = null
        _lastClearedDate = new Date()
        for (let i = 0; i < snapshot.length; i++) {
            _safeDismissRaw(snapshot[i])
        }
        if (IslandState.mode === "notification") {
            IslandState.close()
        }
    }
}
