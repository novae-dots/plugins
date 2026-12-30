pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// How good each phone's mobile signal is, and over what. On caelestia-connect this arrives live
// in the device state; on kdeconnectd it is read from D-Bus.
Singleton {
    id: root

    // Keyed by device id: { type, strength }, with a strength from 0 to 4
    property var signals: ({})

    function icon(deviceId: string): string {
        const strength = signals[deviceId]?.strength ?? 0;
        return `signal_cellular_${Math.max(0, Math.min(4, strength))}_bar`;
    }

    // What the network is called on a phone's own status bar
    function label(deviceId: string): string {
        const type = signals[deviceId]?.type ?? "";
        return ({
                LTE: "4G",
                HSPA: "H",
                UMTS: "3G",
                EDGE: "E",
                GPRS: "G",
                GSM: "2G",
                CDMA: "2G",
                CDMA2000: "3G"
            })[type] ?? (type === "Unknown" ? "" : type);
    }

    function refresh(): void {
        if (KdeConnect.usingCaelestiaConnect) {
            const next = {};
            for (const device of KdeConnect.devices) {
                if ((device.signalStrength ?? -1) >= 0)
                    next[device.id] = {
                        type: device.signalType ?? "",
                        strength: device.signalStrength
                    };
            }
            if (JSON.stringify(next) !== JSON.stringify(root.signals))
                root.signals = next;
            return;
        }

        const next = {};
        for (const device of KdeConnect.devices)
            if (signals[device.id])
                next[device.id] = signals[device.id];
        signals = next;

        for (const device of KdeConnect.devices)
            readerComp.createObject(root, {
                deviceId: device.id
            });
    }

    Component.onCompleted: refresh()

    Connections {
        function onDevicesChanged(): void {
            root.refresh();
        }

        function onActiveBackendChanged(): void {
            root.signals = {};
            root.refresh();
        }

        target: KdeConnect
    }

    Timer {
        running: !KdeConnect.usingCaelestiaConnect && KdeConnect.devices.length > 0
        interval: 30000
        repeat: true
        onTriggered: root.refresh()
    }

    Component {
        id: readerComp

        Process {
            id: reader

            required property string deviceId

            running: true
            command: ["busctl", "--user", "--auto-start=no", "--json=short", "get-property", "org.kde.kdeconnect", `/modules/kdeconnect/devices/${deviceId}/connectivity_report`, "org.kde.kdeconnect.device.connectivity_report", "cellularNetworkType", "cellularNetworkStrength"]

            stdout: StdioCollector {
                id: output
            }
            // A phone that does not report its signal has nothing there to read
            stderr: StdioCollector {}

            onExited: code => { // qmllint disable signal-handler-parameters
                const next = Object.assign({}, root.signals);
                delete next[reader.deviceId];
                try {
                    const [type, strength] = output.text.trim().split("\n").map(line => JSON.parse(line).data);
                    if (code === 0 && strength >= 0)
                        next[reader.deviceId] = {
                            type,
                            strength
                        };
                } catch (e) {
                    // Nothing reported
                }
                if (JSON.stringify(next) !== JSON.stringify(root.signals))
                    root.signals = next;
                Qt.callLater(() => reader.destroy());
            }
        }
    }
}
