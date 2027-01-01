import QtQuick
import Quickshell

// Base contract implemented by each phone daemon backend (e.g. KdeConnectBackend,
// CaelestiaConnectBackend). Inherits Scope so concrete backends can own Process, Socket,
// Timer, and service children without visual overhead.
Scope {
    id: backend

    // --- Identity & discovery ---
    property string backendId: ""               // e.g. "kdeconnect", "caelestia-connect"
    property string name: ""                    // Display name, e.g. "KDE Connect"
    property string icon: "smartphone"          // Icon name for Settings
    property bool probed: false
    property bool installed: false
    property bool preferred: false              // e.g. systemd unit enabled

    // --- Passive detection (for Automatic mode) ---
    // Bound by KdeConnect.qml when Automatic is selected so a backend can detect an
    // externally started daemon without activating it itself.
    property bool passiveWatch: false

    // --- Companion app (optional) ---
    property bool hasApp: false
    function openApp(args: list<string>): void {}

    // --- Lifecycle & status ---
    property bool live: false                   // True only on an active daemon connection
    property bool available: false              // Ready to serve devices and actions
    property bool failed: false                 // Daemon could not be (re)started; Automatic skips this backend
    function resetFailure(): void {
        failed = false;
    }
    property bool managed: false                // True if daemon is managed by the plugin

    function probe(): void {}
    function activate(): void {}
    function deactivate(done: var): void {
        done?.();
    }
    function deactivateDetached(): void {}
    function startService(): void {}

    // --- Normalized reactive state ---
    // Device shape: { id, name, type, paired, reachable, pairState, verificationKey,
    //                 addresses, batteryCharge, batteryCharging }
    property var devices: []                    // Paired & reachable
    property var pairedOffline: []              // Paired & unreachable
    property var unpairedDevices: []            // Reachable & unpaired
    property var transfers: []                  // [{ direction, filename, bytes, total }]
    property var mounts: ({})                   // deviceId -> { mounted, mountPoint, directories }
    property var mountBusy: ({})                // deviceId -> bool
    property var signals: ({})                  // deviceId -> { type, strength } (0..4)

    property bool downloading: false
    property string downloadDevice: ""
    property real downloadProgress: 0
    property string downloadName: ""

    // --- Feature queries ---
    // Standard features: "sftp" | "share" | "clipboard" | "sms" | "commands"
    function supports(device: var, feature: string): bool {
        return feature !== "sms";
    }

    // --- Actions ---
    function refresh(): void {}
    function share(deviceId: string, urls: var): void {}
    function ring(deviceId: string, callback: var): void {
        callback?.(false);
    }
    function sendClipboard(deviceId: string, callback: var): void {
        callback?.(false);
    }
    function ping(deviceId: string, callback: var): void {
        callback?.(false);
    }
    function media(deviceId: string, action: string): void {}
    function mount(deviceId: string): void {}
    function unmount(deviceId: string): void {}
    function refreshMount(deviceId: string): void {}
    function browse(deviceId: string): void {}
    function checkMount(deviceId: string, path: string): void {}
    function syncMounts(): void {}
    function download(deviceId: string, sourcePath: string): void {}
    function cancelDownload(): void {}
    function requestPairing(deviceId: string): void {}
    function acceptPairing(deviceId: string): void {}
    function cancelPairing(deviceId: string): void {}
    function unpair(deviceId: string): void {}
    function writeCommands(deviceId: string, prefix: string, commands: var, on: bool): void {}

    // --- Signals (forwarded by KdeConnect facade from active backend) ---
    signal shared(string device, int count)
    signal shareFailed(string device, string error)
    signal downloaded(string device, string destinationPath)
    signal downloadFailed(string device, string error)
    signal downloadCancelled(string device)
    signal mountChecked(string device, string path, bool reachable)
    signal pairingFailed(string device, string error)
}
