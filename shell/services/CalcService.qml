pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import "../core"

Singleton {
    id: root

    property string query: ""
    property string parsed: ""
    property string value: ""
    property bool hasResult: value !== ""
    property bool hasQalc: false

    property string _pendingQuery: ""
    property string _stdoutBuf: ""

    // Probe qalc once on startup so `auto` backend picks qalc if installed, else built-in Go calc
    Process {
        id: qalcProbe
        command: ["sh", "-c", "command -v qalc >/dev/null 2>&1 && echo yes || echo no"]
        running: true
        stdout: SplitParser {
            onRead: line => {
                root.hasQalc = (line.trim() === "yes")
            }
        }
    }

    Process {
        id: calcProc
        stdout: SplitParser {
            onRead: line => {
                root._stdoutBuf += line + "\n"
            }
        }
        onExited: code => {
            const raw = root._stdoutBuf.trim()
            root._stdoutBuf = ""
            if (code !== 0 || raw === "") {
                root.parsed = ""
                root.value = ""
                return
            }

            const pref = Config.launcher.calculatorBackend || "auto"
            const usedQalc = (pref === "qalc") || (pref === "auto" && root.hasQalc)

            if (usedQalc) {
                const lines = raw.split("\n")
                const last = lines[lines.length - 1].trim()
                if (last === "" || last.toLowerCase().startsWith("error")) {
                    root.parsed = ""
                    root.value = ""
                    return
                }
                // Parse qalc "100 + 10% = 110" or "≈" format cleanly
                const eqIdx = last.lastIndexOf("=")
                const approxIdx = last.lastIndexOf("≈")
                const splitIdx = Math.max(eqIdx, approxIdx)
                if (splitIdx > 0) {
                    root.parsed = last.slice(0, splitIdx + 1).trim()
                    root.value = last.slice(splitIdx + 1).trim()
                } else {
                    root.parsed = root.query + " ="
                    root.value = last
                }
            } else {
                try {
                    const res = JSON.parse(raw)
                    root.parsed = res.parsed || (root.query + " =")
                    root.value = res.value || ""
                } catch (e) {
                    root.parsed = ""
                    root.value = ""
                }
            }
        }
    }

    Process {
        id: copyProc
    }

    Timer {
        id: debounceTimer
        interval: 60
        repeat: false
        onTriggered: root._runEval(root._pendingQuery)
    }

    function evaluate(expr) {
        const clean = (expr || "").trim()
        query = clean
        if (clean === "") {
            debounceTimer.stop()
            calcProc.running = false
            parsed = ""
            value = ""
            return
        }
        _pendingQuery = clean
        debounceTimer.restart()
    }

    function clear() {
        debounceTimer.stop()
        calcProc.running = false
        query = ""
        parsed = ""
        value = ""
    }

    function copyResult(explicitVal) {
        const text = (explicitVal !== undefined && explicitVal !== null && explicitVal !== "") ? String(explicitVal) : value
        if (!text) return
        copyProc.running = false
        copyProc.command = ["nihira-shell", "clip", "copy", text]
        copyProc.running = true
    }

    function _runEval(expr) {
        if (!expr) return
        _stdoutBuf = ""
        calcProc.running = false
        const pref = Config.launcher.calculatorBackend || "auto"
        const useQalc = (pref === "qalc") || (pref === "auto" && hasQalc)
        if (useQalc) {
            calcProc.command = ["qalc", "-u8", expr]
        } else {
            calcProc.command = ["nihira-shell", "calc", "--json", expr]
        }
        calcProc.running = true
    }
}
