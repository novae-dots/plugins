pragma Singleton

import QtQuick
import Quickshell

// Formatting helpers for each phone's mobile signal, populated by the active PhoneBackend.
Singleton {
    id: root

    // Keyed by device id: { type, strength }, with a strength from 0 to 4
    readonly property var signals: KdeConnect.signals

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
}
