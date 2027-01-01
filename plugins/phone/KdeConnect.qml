pragma Singleton

import QtQuick
import Quickshell
import Caelestia.I18n
import qs.components.filedialog
import qs.services

// Unified facade over PhoneBackend implementations. Picks the active backend, serializes
// daemon handoff (deactivate old -> activate new), and proxies state, actions, and signals.
Singleton {
    id: root

    // Values of a device's pairState, matching KDE Connect's PairState
    readonly property int pairNotPaired: 0
    readonly property int pairRequested: 1
    readonly property int pairRequestedByPeer: 2
    readonly property int pairPaired: 3

    CaelestiaConnectBackend {
        id: ccBackend

        passiveWatch: root.runDaemon && PhoneSettings.values.backend === "auto"
    }

    KdeConnectBackend {
        id: kdeBackend
    }

    readonly property list<PhoneBackend> backends: [ccBackend, kdeBackend]
    readonly property bool probed: backends.every(b => b.probed)

    readonly property PhoneBackend active: {
        const pref = PhoneSettings.values.backend;
        const exact = backends.find(b => b.backendId === pref);
        if (exact)
            return exact;
        return backends.find(b => b.live)
            ?? backends.find(b => b.installed && !b.failed && b.preferred)
            ?? backends.find(b => b.installed && !b.failed)
            ?? backends.find(b => b.installed)
            ?? kdeBackend;
    }

    readonly property string backendName: active.name
    readonly property bool hasApp: active.hasApp
    readonly property bool available: active.available
    readonly property var devices: active.devices
    readonly property var pairedOffline: active.pairedOffline
    readonly property var allPaired: [...devices, ...pairedOffline]
    readonly property var unpairedDevices: active.unpairedDevices
    readonly property var pairRequests: unpairedDevices.filter(d => (d.pairState ?? pairNotPaired) === pairRequestedByPeer)
    readonly property var primary: devices[0] ?? pairedOffline[0] ?? null
    readonly property var transfers: active.transfers
    readonly property real transferProgress: {
        if (transfers.length === 0)
            return -1;
        let done = 0;
        let total = 0;
        for (const t of transfers) {
            if ((t.total ?? 0) > 0) {
                done += t.bytes ?? 0;
                total += t.total;
            }
        }
        return total > 0 ? Math.max(0, Math.min(1, done / total)) : -1;
    }

    readonly property bool downloading: active.downloading
    readonly property string downloadDevice: active.downloadDevice
    readonly property real downloadProgress: active.downloadProgress
    property string downloadName: ""
    // Only while there is a phone to do something with: one in reach, or one asking to be paired
    readonly property bool barShown: available && (devices.length > 0 || pairRequests.length > 0)

    readonly property var mounts: active.mounts
    readonly property var mountBusy: active.mountBusy
    readonly property var signals: active.signals
    readonly property bool managed: active.managed

    property bool runDaemon: false
    property PhoneBackend _running: null
    property bool daemonBusy: false
    property bool _syncPending: false

    signal shared(string device, int count)
    signal shareFailed(string device, string error)
    signal downloaded(string device, string destinationPath)
    signal downloadFailed(string device, string error)
    signal downloadCancelled(string device)
    signal mountChecked(string device, string path, bool reachable)
    signal pairingFailed(string device, string error)

    function _syncActive(): void {
        if (!probed && runDaemon)
            return;
        if (daemonBusy) {
            if (!runDaemon && _running) {
                _running.deactivateDetached();
                _running = null;
            }
            _syncPending = true;
            return;
        }

        if (!runDaemon) {
            if (_running) {
                _running.deactivateDetached();
                _running = null;
            }
            return;
        }

        const next = root.active;
        if (_running === next)
            return;

        daemonBusy = true;
        const finish = () => {
            // Re-read root.active in case the setting changed while stopping the previous backend
            const target = root.runDaemon ? root.active : null;
            root._running = target;
            if (target)
                target.activate();
            root.daemonBusy = false;
            if (root._syncPending) {
                root._syncPending = false;
                root._syncActive();
            }
        };

        if (_running)
            _running.deactivate(finish);
        else
            finish();
    }

    function supports(device: var, feature: string): bool {
        return active.supports(device, feature);
    }

    function isReachable(device: var): bool {
        return !!device && (device.reachable ?? true);
    }

    function deviceIcon(device: var): string {
        switch (device?.type) {
        case "tablet":
            return "tablet_android";
        case "tv":
            return "tv";
        case "laptop":
            return "laptop";
        case "desktop":
            return "desktop_windows";
        default:
            return "smartphone";
        }
    }

    function isPaired(deviceId: string): bool {
        return devices.some(d => d.id === deviceId);
    }

    function isMounted(deviceId: string): bool {
        return mounts[deviceId]?.mounted === true;
    }

    function isMountBusy(deviceId: string): bool {
        return mountBusy[deviceId] === true;
    }

    function mountPoint(deviceId: string): string {
        return mounts[deviceId]?.mountPoint ?? "";
    }

    function directories(deviceId: string): var {
        return mounts[deviceId]?.directories ?? {};
    }

    function storageRoot(deviceId: string): string {
        return Object.keys(directories(deviceId)).sort((a, b) => a.length - b.length)[0] ?? "";
    }

    function refresh(): void {
        active.refresh();
    }

    function share(deviceId: string, urls: var): void {
        active.share(deviceId, urls);
    }

    function ring(deviceId: string, callback: var): void {
        active.ring(deviceId, callback);
    }

    function sendClipboard(deviceId: string, callback: var): void {
        active.sendClipboard(deviceId, callback);
    }

    function ping(deviceId: string, callback: var): void {
        active.ping(deviceId, callback);
    }

    function media(deviceId: string, action: string): void {
        active.media(deviceId, action);
    }

    function browse(deviceId: string): void {
        active.browse(deviceId);
    }

    function pickAndShare(deviceId: string): void {
        if (!isPaired(deviceId))
            return;
        sharePicker.deviceId = deviceId;
        sharePicker.open();
    }

    function openApp(args: list<string>): void {
        active.openApp(args);
    }

    function download(deviceId: string, sourcePath: string): void {
        downloadName = sourcePath.split("/").pop();
        active.downloadName = downloadName;
        active.download(deviceId, sourcePath);
    }

    function cancelDownload(): void {
        active.cancelDownload();
    }

    function mount(deviceId: string): void {
        active.mount(deviceId);
    }

    function unmount(deviceId: string): void {
        active.unmount(deviceId);
    }

    function refreshMount(deviceId: string): void {
        active.refreshMount(deviceId);
    }

    function checkMount(deviceId: string, path: string): void {
        active.checkMount(deviceId, path);
    }

    function syncMounts(): void {
        active.syncMounts();
    }

    function requestPairing(deviceId: string): void {
        active.requestPairing(deviceId);
    }

    function acceptPairing(deviceId: string): void {
        active.acceptPairing(deviceId);
    }

    function cancelPairing(deviceId: string): void {
        active.cancelPairing(deviceId);
    }

    function unpair(deviceId: string): void {
        active.unpair(deviceId);
    }

    readonly property bool anyFailed: active.failed

    // Clears every backend's failed state and tries the daemon again
    function retry(): void {
        for (const b of backends)
            b.resetFailure();
        active.startService();
    }

    function startService(): void {
        active.startService();
    }

    function writeCommands(deviceId: string, prefix: string, commands: var, on: bool): void {
        active.writeCommands(deviceId, prefix, commands, on);
    }

    Component.onCompleted: {
        for (const b of backends)
            b.probe();
    }
    onProbedChanged: {
        if (probed)
            _syncActive();
    }
    onRunDaemonChanged: {
        if (runDaemon && !probed) {
            for (const b of backends)
                if (!b.probed)
                    b.probe();
        } else {
            _syncActive();
        }
    }
    onActiveChanged: _syncActive()

    Connections {
        function onShared(device: string, count: int): void {
            root.shared(device, count);
        }

        function onShareFailed(device: string, error: string): void {
            root.shareFailed(device, error);
        }

        function onDownloaded(device: string, destinationPath: string): void {
            root.downloaded(device, destinationPath);
        }

        function onDownloadFailed(device: string, error: string): void {
            root.downloadFailed(device, error);
        }

        function onDownloadCancelled(device: string): void {
            root.downloadCancelled(device);
        }

        function onMountChecked(device: string, path: string, reachable: bool): void {
            root.mountChecked(device, path, reachable);
        }

        function onPairingFailed(device: string, error: string): void {
            root.pairingFailed(device, error);
        }

        target: root.active
    }

    FileDialog {
        id: sharePicker

        property string deviceId

        title: Tr.tr("Send to phone")
        onAccepted: path => root.share(deviceId, [Shelf.uriFor(path)])
    }
}
