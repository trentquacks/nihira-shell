pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Bluetooth
import Quickshell.Networking
import Quickshell.Services.UPower
import Quickshell.Io
import "../core"

Singleton {
    id: root

    // --- Battery (UPower, auto-hides on desktops) ---
    readonly property var batteryDev: UPower.displayDevice
    readonly property bool hasBattery: batteryDev !== null && batteryDev !== undefined && !!batteryDev.isLaptopBattery
    readonly property bool showBattery: {
        const pref = Config.controlCenter.showBattery || "auto"
        if (pref === "never") return false
        if (pref === "always") return true
        return hasBattery
    }
    readonly property int batteryPercent: hasBattery ? Math.round((batteryDev.percentage || 0) * 100) : 100
    readonly property bool batteryCharging: hasBattery && (
        batteryDev.state === UPowerDeviceState.Charging ||
        batteryDev.state === UPowerDeviceState.FullyCharged ||
        batteryDev.state === UPowerDeviceState.PendingCharge
    )
    readonly property string batteryStatusLabel: {
        if (!hasBattery) return ""
        if (batteryDev.state === UPowerDeviceState.FullyCharged) return "Full"
        if (batteryCharging) return "Plugged in"
        return "Battery"
    }

    // --- Network (native Quickshell.Networking) ---
    readonly property var netDevices: Networking.devices ? Networking.devices.values : []

    readonly property var wifiDevice: {
        for (let i = 0; i < netDevices.length; i++) {
            const d = netDevices[i]
            if (d && d.type === DeviceType.Wifi) return d
        }
        return null
    }

    readonly property var wiredDevice: {
        for (let i = 0; i < netDevices.length; i++) {
            const d = netDevices[i]
            if (d && d.type === DeviceType.Wired) return d
        }
        return null
    }

    readonly property bool hasWifiHardware: wifiDevice !== null
    readonly property bool wifiEnabled: !!Networking.wifiEnabled
    readonly property bool wiredConnected: wiredDevice !== null && !!wiredDevice.connected

    readonly property var connectedWifiNetwork: {
        if (!wifiDevice || !wifiDevice.networks) return null
        const nets = wifiDevice.networks.values
        for (let i = 0; i < nets.length; i++) {
            if (nets[i] && nets[i].connected) return nets[i]
        }
        return null
    }

    readonly property bool networkActive: (hasWifiHardware && wifiEnabled) || wiredConnected
    readonly property string networkTitle: hasWifiHardware ? "Wi-Fi" : "Network"
    readonly property string networkSubtitle: {
        if (connectedWifiNetwork && connectedWifiNetwork.name) return connectedWifiNetwork.name
        if (wiredConnected) return "Wired"
        if (hasWifiHardware && wifiEnabled) return "Not connected"
        return "Off"
    }
    readonly property bool networkIsWiredOnly: !hasWifiHardware && wiredConnected

    readonly property bool wifiScanning: wifiDevice ? !!wifiDevice.scannerEnabled : false

    // Deduplicated, sorted Wi-Fi network list (Connected -> Known -> Strongest signal)
    readonly property var wifiNetworks: {
        if (!wifiDevice || !wifiDevice.networks || !wifiEnabled) return []
        const raw = wifiDevice.networks.values
        const byName = {}
        for (let i = 0; i < raw.length; i++) {
            const n = raw[i]
            if (!n || !n.name || n.name.trim() === "") continue
            const prev = byName[n.name]
            if (!prev || n.connected || (!prev.connected && (n.signalStrength || 0) > (prev.signalStrength || 0))) {
                byName[n.name] = n
            }
        }
        const out = Object.keys(byName).map(k => byName[k])
        out.sort((a, b) => {
            if (a.connected !== b.connected) return a.connected ? -1 : 1
            if (a.known !== b.known) return a.known ? -1 : 1
            const sa = a.signalStrength || 0
            const sb = b.signalStrength || 0
            if (Math.abs(sb - sa) > 0.01) return sb - sa
            return (a.name || "").localeCompare(b.name || "")
        })
        return out
    }

    function isWifiSecured(net) {
        if (!net) return false
        return net.security !== WifiSecurityType.Open &&
               net.security !== WifiSecurityType.Owe &&
               net.security !== WifiSecurityType.Unknown
    }

    function setWifiScanning(enabled) {
        if (wifiDevice) {
            wifiDevice.scannerEnabled = !!enabled
        }
    }

    function connectWifi(net, psk) {
        if (!net) return
        if (psk !== undefined && psk !== null && String(psk).length > 0) {
            net.connectWithPsk(String(psk))
        } else {
            net.connect()
        }
    }

    function disconnectWifi(net) {
        if (!net) return
        net.disconnect()
    }

    function forgetWifi(net) {
        if (!net) return
        net.forget()
    }

    function toggleNetwork() {
        if (hasWifiHardware) {
            Networking.wifiEnabled = !Networking.wifiEnabled
        }
    }

    // --- Bluetooth (native Quickshell.Bluetooth) ---
    readonly property var btAdapter: Bluetooth.defaultAdapter
    readonly property bool hasBluetooth: btAdapter !== null && btAdapter !== undefined
    readonly property bool btEnabled: hasBluetooth && !!btAdapter.enabled
    readonly property bool btDiscovering: hasBluetooth && !!btAdapter.discovering

    // Sorted Bluetooth devices (Connected -> Paired -> Named nearby devices; filters raw unnamed MAC noise)
    readonly property var btDevices: {
        if (!btEnabled || !Bluetooth.devices) return []
        const raw = Bluetooth.devices.values
        const out = []
        for (let i = 0; i < raw.length; i++) {
            const d = raw[i]
            if (!d) continue
            const label = (d.name || d.deviceName || "").trim()
            if (!d.connected && !d.paired) {
                // Skip unnamed MAC-only BLE advertisements when scanning
                if (label === "" || /^([0-9A-Fa-f]{2}[:-]){5}[0-9A-Fa-f]{2}$/.test(label)) continue
            }
            out.push(d)
        }
        out.sort((a, b) => {
            if (a.connected !== b.connected) return a.connected ? -1 : 1
            if (a.paired !== b.paired) return a.paired ? -1 : 1
            const na = (a.name || a.deviceName || a.address || "").toLowerCase()
            const nb = (b.name || b.deviceName || b.address || "").toLowerCase()
            return na.localeCompare(nb)
        })
        return out
    }

    readonly property string btConnectedName: {
        if (!btEnabled || !Bluetooth.devices) return ""
        const devs = Bluetooth.devices.values
        for (let i = 0; i < devs.length; i++) {
            const d = devs[i]
            if (d && d.connected) return d.name || d.deviceName || "Connected"
        }
        return ""
    }

    readonly property string btSubtitle: {
        if (!hasBluetooth) return "Unavailable"
        if (!btEnabled) return "Off"
        return btConnectedName !== "" ? btConnectedName : "On"
    }

    function btIconFor(dev) {
        const ic = String((dev && dev.icon) || "").toLowerCase()
        if (ic.indexOf("headphone") >= 0 || ic.indexOf("headset") >= 0 || ic.indexOf("audio") >= 0) return "headphones"
        if (ic.indexOf("keyboard") >= 0) return "keyboard"
        if (ic.indexOf("mouse") >= 0) return "mouse"
        if (ic.indexOf("gaming") >= 0 || ic.indexOf("joypad") >= 0) return "gamepad"
        if (ic.indexOf("phone") >= 0) return "phone"
        if (ic.indexOf("computer") >= 0) return "computer"
        return "bluetooth"
    }

    function setBtDiscovering(enabled) {
        if (!hasBluetooth) return
        if (enabled && !btEnabled) return
        btAdapter.discovering = !!enabled
        if (enabled) {
            btScanAutoStop.restart()
        } else {
            btScanAutoStop.stop()
        }
    }

    Timer {
        id: btScanAutoStop
        interval: 15000
        repeat: false
        onTriggered: {
            if (root.hasBluetooth && root.btAdapter.discovering) {
                root.btAdapter.discovering = false
            }
        }
    }

    function toggleBtDevice(dev) {
        if (!dev) return
        if (dev.connected) {
            dev.disconnect()
        } else if (dev.paired) {
            dev.connect()
        } else {
            dev.trusted = true
            dev.pair()
        }
    }

    function forgetBtDevice(dev) {
        if (!dev) return
        dev.forget()
    }

    function toggleBluetooth() {
        if (hasBluetooth) {
            if (btAdapter.enabled) {
                setBtDiscovering(false)
            }
            btAdapter.enabled = !btAdapter.enabled
        }
    }

    // --- Focus / Do Not Disturb ---
    readonly property bool focusActive: !!Config.state.dnd
    function toggleFocus() {
        Config.state.dnd = !Config.state.dnd
    }

    // --- Night Light (hyprsunset via native hyprctl IPC + managed Process fallback) ---
    property bool nightLightActive: !!Config.state.nightLight
    readonly property int nightLightTemp: Config.controlCenter.nightLightTemp || 4000
    readonly property string nightLightSubtitle: nightLightActive ? (nightLightTemp + "K") : "Off"
    property int _nightLightRetries: 0

    onNightLightTempChanged: {
        if (nightLightActive) {
            nightLightApplyTimer.restart()
        }
    }

    // Startup probe: verify whether a hyprsunset daemon is active on the Hyprland socket.
    // If absent, clear any stale persisted state; if active and persisted ON, sync target temp.
    Process {
        id: hyprsunsetProbe
        command: ["hyprctl", "hyprsunset", "temperature"]
        running: true
        onExited: code => {
            if (code !== 0) {
                if (root.nightLightActive) {
                    root.nightLightActive = false
                }
                if (Config.state.nightLight) {
                    Config.state.nightLight = false
                }
            } else if (root.nightLightActive) {
                root._dispatchNightLightIpc(true, root.nightLightTemp)
            }
        }
    }

    // Managed fallback daemon spawned cleanly only when no external hyprsunset is listening.
    Process {
        id: hyprsunsetDaemon
        onExited: code => {
            if (root.nightLightActive && code !== 0) {
                root.nightLightActive = false
                Config.state.nightLight = false
            }
        }
    }

    Process {
        id: hyprsunsetIpc
        property bool wantEnabled: false
        property int wantTemp: 4000

        onExited: code => {
            if (code === 0) {
                root._nightLightRetries = 0
                return
            }
            if (wantEnabled) {
                if (!hyprsunsetDaemon.running) {
                    root._nightLightRetries = 0
                    hyprsunsetDaemon.command = ["hyprsunset", "-t", String(wantTemp)]
                    hyprsunsetDaemon.running = true
                } else if (root._nightLightRetries < 4) {
                    // Managed daemon is still opening its IPC socket; retry shortly
                    root._nightLightRetries += 1
                    nightLightRetryTimer.restart()
                }
            } else if (hyprsunsetDaemon.running) {
                // Disabled before managed daemon socket came up -> terminate cleanly
                hyprsunsetDaemon.running = false
            }
        }
    }

    Timer {
        id: nightLightApplyTimer
        interval: 35
        repeat: false
        onTriggered: root._dispatchNightLightIpc(root.nightLightActive, root.nightLightTemp)
    }

    Timer {
        id: nightLightRetryTimer
        interval: 180
        repeat: false
        onTriggered: root._dispatchNightLightIpc(root.nightLightActive, root.nightLightTemp)
    }

    function _dispatchNightLightIpc(enabled, temp) {
        hyprsunsetIpc.running = false
        hyprsunsetIpc.wantEnabled = enabled
        hyprsunsetIpc.wantTemp = temp
        if (enabled) {
            hyprsunsetIpc.command = ["hyprctl", "hyprsunset", "temperature", String(temp)]
        } else {
            hyprsunsetIpc.command = ["hyprctl", "hyprsunset", "identity"]
        }
        hyprsunsetIpc.running = true
    }

    function setNightLight(enabled) {
        const next = !!enabled
        nightLightActive = next
        Config.state.nightLight = next
        _nightLightRetries = 0
        nightLightApplyTimer.stop()
        nightLightRetryTimer.stop()
        _dispatchNightLightIpc(next, nightLightTemp)
    }

    function toggleNightLight() {
        setNightLight(!nightLightActive)
    }

    // --- Display Brightness (live kernel sysfs watcher -> auto-hides on desktop, triggers OSD on laptops) ---
    property bool brightnessAvailable: false
    property real brightness: 0.75
    property bool _brightnessInitialized: false
    property double _lastLocalBrightnessSetMs: 0
    signal brightnessChangedExternally(real value)

    readonly property bool showBrightness: {
        const pref = Config.controlCenter.showBrightness || "auto"
        if (pref === "never") return false
        if (pref === "always") return true
        return brightnessAvailable
    }

    Process {
        id: brightnessWatchProc
        command: ["nihira-shell", "brightness-watch"]
        running: true
        stdout: SplitParser {
            onRead: line => {
                const s = (line || "").trim()
                if (s === "" || s === "none") {
                    root.brightnessAvailable = false
                    root._brightnessInitialized = true
                    return
                }
                const ratio = parseFloat(s)
                if (isNaN(ratio)) return
                const clamped = Math.max(0.0, Math.min(1.0, ratio))
                root.brightnessAvailable = true

                if (!root._brightnessInitialized) {
                    root.brightness = clamped
                    root._brightnessInitialized = true
                    return
                }

                // Ignore echo from our own slider drag inside Control Center
                const now = Date.now()
                if (now - root._lastLocalBrightnessSetMs < 250) {
                    return
                }

                if (Math.abs(clamped - root.brightness) >= 0.004) {
                    root.brightness = clamped
                    root.brightnessChangedExternally(clamped)
                }
            }
        }
    }

    Process {
        id: brightnessSetter
    }

    function setBrightness(v) {
        const clamped = Math.max(0.01, Math.min(1.0, v))
        brightness = clamped
        _lastLocalBrightnessSetMs = Date.now()
        if (!brightnessAvailable) return
        const pct = Math.round(clamped * 100)
        brightnessSetter.running = false
        brightnessSetter.command = ["nihira-shell", "brightness", "set", String(pct)]
        brightnessSetter.running = true
    }

    // --- Hardware Caps Lock LED Watcher (kernel sysfs, <0.005% CPU, works globally & on lock screen) ---
    property bool capsLockOn: false
    property bool _capsInitialized: false
    signal capsLockToggled(bool enabled)

    Process {
        id: capsWatchProc
        command: ["nihira-shell", "capslock-watch"]
        running: true
        stdout: SplitParser {
            onRead: line => {
                const s = (line || "").trim()
                if (s !== "0" && s !== "1") return
                const on = (s === "1")
                if (!root._capsInitialized) {
                    root.capsLockOn = on
                    root._capsInitialized = true
                    return
                }
                if (on !== root.capsLockOn) {
                    root.capsLockOn = on
                    root.capsLockToggled(on)
                }
            }
        }
    }
}
