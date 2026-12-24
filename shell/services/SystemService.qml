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

    function toggleNetwork() {
        if (hasWifiHardware) {
            Networking.wifiEnabled = !Networking.wifiEnabled
        }
    }

    // --- Bluetooth (native Quickshell.Bluetooth) ---
    readonly property var btAdapter: Bluetooth.defaultAdapter
    readonly property bool hasBluetooth: btAdapter !== null && btAdapter !== undefined
    readonly property bool btEnabled: hasBluetooth && !!btAdapter.enabled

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

    function toggleBluetooth() {
        if (hasBluetooth) {
            btAdapter.enabled = !btAdapter.enabled
        }
    }

    // --- Focus / Do Not Disturb ---
    readonly property bool focusActive: !!Config.state.dnd
    function toggleFocus() {
        Config.state.dnd = !Config.state.dnd
    }

    // --- Night Light (hyprsunset) ---
    property bool nightLightActive: !!Config.state.nightLight
    readonly property int nightLightTemp: Config.controlCenter.nightLightTemp || 4000
    readonly property string nightLightSubtitle: nightLightActive ? (nightLightTemp + "K") : "Off"

    Process {
        id: hyprsunsetCheck
        command: ["sh", "-c", "pgrep -x hyprsunset >/dev/null && echo on || echo off"]
        running: true
        stdout: SplitParser {
            onRead: line => {
                const runningNow = line.trim() === "on"
                root.nightLightActive = runningNow
                Config.state.nightLight = runningNow
            }
        }
    }

    Process {
        id: hyprsunsetRunner
    }

    function setNightLight(enabled) {
        nightLightActive = enabled
        Config.state.nightLight = enabled
        hyprsunsetRunner.running = false
        if (enabled) {
            hyprsunsetRunner.command = [
                "sh", "-c",
                "pkill -x hyprsunset >/dev/null 2>&1 || true; nohup hyprsunset -t " + nightLightTemp + " >/dev/null 2>&1 &"
            ]
        } else {
            hyprsunsetRunner.command = ["sh", "-c", "pkill -x hyprsunset >/dev/null 2>&1 || true"]
        }
        hyprsunsetRunner.running = true
    }

    function toggleNightLight() {
        setNightLight(!nightLightActive)
    }

    // --- Display Brightness (auto-detects laptop backlight -> hides cleanly on desktop) ---
    property bool brightnessAvailable: false
    property real brightness: 0.75

    readonly property bool showBrightness: {
        const pref = Config.controlCenter.showBrightness || "auto"
        if (pref === "never") return false
        if (pref === "always") return true
        return brightnessAvailable
    }

    Process {
        id: brightnessProbe
        command: ["sh", "-c", "if command -v brightnessctl >/dev/null 2>&1 && ls /sys/class/backlight/* >/dev/null 2>&1; then brightnessctl -m | cut -d, -f4 | tr -d '%'; else echo none; fi"]
        running: true
        stdout: SplitParser {
            onRead: line => {
                const s = line.trim()
                if (s === "none" || s === "") {
                    root.brightnessAvailable = false
                    return
                }
                const pct = parseInt(s, 10)
                if (!isNaN(pct)) {
                    root.brightnessAvailable = true
                    root.brightness = Math.max(0.05, Math.min(1.0, pct / 100.0))
                }
            }
        }
    }

    Process {
        id: brightnessSetter
    }

    function setBrightness(v) {
        const clamped = Math.max(0.05, Math.min(1.0, v))
        brightness = clamped
        if (!brightnessAvailable) return
        const pct = Math.round(clamped * 100)
        brightnessSetter.running = false
        brightnessSetter.command = ["brightnessctl", "set", pct + "%"]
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
