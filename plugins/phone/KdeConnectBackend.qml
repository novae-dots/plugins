import QtCore
import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia.I18n
import Caelestia.Services

// KDE Connect backend: talks to kdeconnectd over D-Bus (via KdeConnectDaemon), kdeconnect-cli,
// busctl (cellular signal & runcommand configChanged), and manages the transient systemd unit.
PhoneBackend {
    id: root

    backendId: "kdeconnect"
    name: "KDE Connect"
    icon: "smartphone"
    hasApp: false

    readonly property string unitName: "caelestia-kdeconnect"
    property bool _wantActive: false
    property bool _busy: false
    property bool _pendingSync: false
    property var _deactivateDone: []
    property string _pendingBrowse: ""
    property var _offlineDevices: []

    live: daemon.available
    available: daemon.available
    devices: daemon.devices.filter(d => d.paired)
    pairedOffline: _offlineDevices
    unpairedDevices: daemon.devices.filter(d => !d.paired)
    transfers: {
        if (daemon.downloading)
            return [{
                    direction: "download",
                    filename: root.downloadName || Tr.tr("File"),
                    bytes: Math.round(daemon.downloadProgress * 100),
                    total: 100
                }];
        return [];
    }
    downloading: daemon.downloading
    downloadDevice: daemon.downloadDevice
    downloadProgress: daemon.downloadProgress

    function _command(args: list<string>, callback: var): void {
        const proc = commandComp.createObject(root, {
            command: args,
            callback
        });
        proc.running = true;
    }

    function _checkManaged(): void {
        _command(["systemctl", "--user", "is-active", "--quiet", unitName], code => root.managed = code === 0);
    }

    function _drainDeactivate(): void {
        const cbs = _deactivateDone;
        _deactivateDone = [];
        for (const cb of cbs)
            cb?.();
    }

    function _finishSync(): void {
        _busy = false;
        _checkManaged();
        if (_pendingSync) {
            _pendingSync = false;
            _syncUnit();
        } else if (!_wantActive) {
            // Stopped while the daemon was still starting: deactivateDetached() saw managed=false
            _command(["systemctl", "--user", "is-active", "--quiet", unitName], code => {
                if (code === 0 && !root._wantActive) {
                    root.managed = false;
                    Quickshell.execDetached(["systemctl", "--user", "stop", root.unitName]);
                }
                root._drainDeactivate();
            });
        }
    }

    function _syncUnit(): void {
        if (_busy) {
            _pendingSync = true;
            return;
        }
        _busy = true;
        const want = _wantActive;
        _command(["systemctl", "--user", "is-active", "--quiet", unitName], unitCode => {
            root.managed = unitCode === 0;
            if (want && !root.managed) {
                // Leave an externally started daemon alone instead of launching a second one
                _command(["busctl", "--user", "status", "org.kde.kdeconnect"], busCode => {
                    if (busCode === 0) {
                        root.failed = false;
                        root._finishSync();
                        return;
                    }
                    _command(["systemd-run", "--user", `--unit=${root.unitName}`, "--collect", "--quiet", "kdeconnectd"], startCode => {
                        root.failed = startCode !== 0;
                        if (startCode !== 0)
                            console.warn(lc, "Failed to start kdeconnectd");
                        root._finishSync();
                    });
                });
            } else if (!want && root.managed) {
                _command(["systemctl", "--user", "stop", unitName], stopCode => {
                    if (stopCode !== 0)
                        console.warn(lc, "Failed to stop kdeconnectd");
                    root._finishSync();
                });
            } else {
                root._finishSync();
            }
        });
    }

    function _isPaired(deviceId: string): bool {
        return devices.some(d => d.id === deviceId);
    }

    function _isMounted(deviceId: string): bool {
        return mounts[deviceId]?.mounted === true;
    }

    function _isMountBusy(deviceId: string): bool {
        return mountBusy[deviceId] === true;
    }

    function _storageRoot(deviceId: string): string {
        const dirs = mounts[deviceId]?.directories ?? {};
        return Object.keys(dirs).sort((a, b) => a.length - b.length)[0] ?? "";
    }

    function _setMountBusy(deviceId: string, busy: bool): void {
        const next = Object.assign({}, mountBusy);
        next[deviceId] = busy;
        mountBusy = next;
    }

    function _setMountState(deviceId: string, mounted: bool, mountPoint: string, directories: var): void {
        const next = Object.assign({}, mounts);
        next[deviceId] = {
            mounted,
            mountPoint,
            directories
        };
        mounts = next;
    }

    function _refreshAway(): void {
        if (devices.length > 0) {
            if (_offlineDevices.length > 0)
                _offlineDevices = [];
            return;
        }
        if (available && !awayProc.running)
            awayProc.running = true;
    }

    function _refreshSignals(): void {
        const next = {};
        for (const device of devices)
            if (signals[device.id])
                next[device.id] = signals[device.id];
        signals = next;

        for (const device of devices)
            signalReaderComp.createObject(root, {
                deviceId: device.id
            });
    }

    function _decodeBytes(value: var): string {
        if (typeof value === "string")
            return value;
        const bytes = new Uint8Array(value);
        let escaped = "";
        for (const byte of bytes)
            escaped += "%" + byte.toString(16).padStart(2, "0");
        return decodeURIComponent(escaped);
    }

    // --- PhoneBackend contract ---
    function probe(): void {
        probeProc.running = true;
    }

    function activate(): void {
        _wantActive = true;
        _syncUnit();
        _refreshAway();
        _refreshSignals();
        syncMounts();
    }

    function deactivate(done: var): void {
        _wantActive = false;
        if (done)
            _deactivateDone.push(done);
        _syncUnit();
    }

    function deactivateDetached(): void {
        _wantActive = false;
        if (managed)
            Quickshell.execDetached(["systemctl", "--user", "stop", unitName]);
        _drainDeactivate();
    }

    function startService(): void {
        activate();
    }

    function refresh(): void {
        daemon.refresh();
    }

    function share(deviceId: string, urls: var): void {
        if (!_isPaired(deviceId) || !urls || urls.length === 0)
            return;
        daemon.share(deviceId, urls);
    }

    function ring(deviceId: string, callback: var): void {
        if (!deviceId)
            return;
        _command(["kdeconnect-cli", "-d", deviceId, "--ring"], code => callback?.(code === 0));
    }

    function sendClipboard(deviceId: string, callback: var): void {
        if (!deviceId)
            return;
        _command(["kdeconnect-cli", "-d", deviceId, "--send-clipboard"], code => callback?.(code === 0));
    }

    function ping(deviceId: string, callback: var): void {
        if (!deviceId)
            return;
        _command(["kdeconnect-cli", "-d", deviceId, "--ping"], code => callback?.(code === 0));
    }

    function mount(deviceId: string): void {
        if (!_isPaired(deviceId) || _isMountBusy(deviceId))
            return;
        _setMountBusy(deviceId, true);
        daemon.mount(deviceId);
    }

    function unmount(deviceId: string): void {
        if (!deviceId || _isMountBusy(deviceId))
            return;
        _setMountBusy(deviceId, true);
        daemon.unmount(deviceId);
    }

    function refreshMount(deviceId: string): void {
        if (deviceId)
            daemon.refreshMount(deviceId);
    }

    function browse(deviceId: string): void {
        if (!deviceId)
            return;
        if (_isMounted(deviceId)) {
            const path = _storageRoot(deviceId) || (mounts[deviceId]?.mountPoint ?? "");
            if (path)
                Quickshell.execDetached(["xdg-open", path]);
        } else {
            _pendingBrowse = deviceId;
            mount(deviceId);
        }
    }

    function checkMount(deviceId: string, path: string): void {
        if (deviceId && path)
            daemon.checkMount(deviceId, path);
    }

    function syncMounts(): void {
        const ids = devices.map(d => d.id);
        const keep = state => {
            const next = {};
            for (const id of ids)
                if (state[id] !== undefined)
                    next[id] = state[id];
            return next;
        };
        mounts = keep(mounts);
        mountBusy = keep(mountBusy);
        for (const id of ids)
            daemon.refreshMount(id);
    }

    function download(deviceId: string, sourcePath: string): void {
        if (!_isPaired(deviceId) || !sourcePath)
            return;
        if (_isMountBusy(deviceId)) {
            downloadFailed(deviceId, Tr.tr("Phone storage is busy"));
            return;
        }
        downloadName = sourcePath.split("/").pop();
        daemon.download(deviceId, sourcePath);
    }

    function cancelDownload(): void {
        daemon.cancelDownload();
    }

    function requestPairing(deviceId: string): void {
        if (deviceId)
            daemon.requestPairing(deviceId);
    }

    function acceptPairing(deviceId: string): void {
        if (deviceId)
            daemon.acceptPairing(deviceId);
    }

    function cancelPairing(deviceId: string): void {
        if (deviceId)
            daemon.cancelPairing(deviceId);
    }

    function unpair(deviceId: string): void {
        if (!_isPaired(deviceId))
            return;
        if (downloading && downloadDevice === deviceId)
            cancelDownload();
        daemon.unpair(deviceId);
    }

    function writeCommands(deviceId: string, prefix: string, commands: var, on: bool): void {
        if (!/^\w+$/.test(deviceId))
            return;

        const store = storeComp.createObject(root, {
            location: `file://${Quickshell.env("XDG_CONFIG_HOME") || `${Quickshell.env("HOME")}/.config`}/kdeconnect/${deviceId}/kdeconnect_runcommand/config`
        });

        const text = _decodeBytes(store.value("commands", ""));
        let current = {};
        try {
            current = text ? JSON.parse(text) : {};
        } catch (e) {
            console.warn(lc, `Could not read the commands of ${deviceId}`);
            store.destroy();
            return;
        }

        const next = {};
        for (const key of Object.keys(current))
            if (!key.startsWith(prefix))
                next[key] = current[key];
        if (on)
            Object.assign(next, commands);

        if (JSON.stringify(next) !== JSON.stringify(current)) {
            store.setValue("commands", JSON.stringify(next));
            store.sync();
            Quickshell.execDetached(["busctl", "--user", "emit", `/kdeconnect/${deviceId}/kdeconnect_runcommand`, "org.kde.kdeconnect.config", "configChanged"]);
        }
        store.destroy();
    }

    onDevicesChanged: {
        _refreshAway();
        if (_wantActive) {
            _refreshSignals();
            syncMounts();
        }
    }

    onAvailableChanged: {
        _checkManaged();
        _refreshAway();
    }

    Process {
        id: probeProc

        command: ["sh", "-c", "(command -v kdeconnectd >/dev/null 2>&1 || [ -x /usr/lib/kdeconnectd ]) && echo 1 || echo 0"]

        stdout: StdioCollector {
            onStreamFinished: {
                root.installed = text.trim() === "1";
                root.probed = true;
            }
        }
    }

    Process {
        id: awayProc

        command: ["kdeconnect-cli", "--list-devices"]

        stdout: StdioCollector {
            onStreamFinished: {
                const match = text.split("\n").map(l => l.match(/^- (.+): (\S+) \(paired/)).find(m => m);
                root._offlineDevices = match ? [{
                        id: match[2],
                        name: match[1],
                        type: "phone",
                        paired: true,
                        reachable: false,
                        pairState: 3,
                        verificationKey: "",
                        addresses: [],
                        batteryCharge: -1,
                        batteryCharging: false
                    }] : [];
            }
        }
    }

    Timer {
        running: root._wantActive && root.devices.length > 0
        interval: 30000
        repeat: true
        onTriggered: root._refreshSignals()
    }

    KdeConnectDaemon {
        id: daemon

        onAvailableChanged: root._checkManaged()
        onDevicesChanged: if (root._wantActive)
            root.syncMounts()
        onShared: (device, count) => root.shared(device, count)
        onShareFailed: (device, error) => {
            console.warn(lc, `Failed to share with ${device}: ${error}`);
            root.shareFailed(device, error);
        }
        onDownloaded: (device, destinationPath) => root.downloaded(device, destinationPath)
        onDownloadFailed: (device, error) => {
            console.warn(lc, `Failed to download from ${device}: ${error}`);
            root.downloadFailed(device, error);
        }
        onDownloadCancelled: device => root.downloadCancelled(device)
        onMountStateChanged: (device, mounted, mountPoint, directories) => {
            root._setMountBusy(device, false);
            root._setMountState(device, mounted, mountPoint, directories);
            if (mounted && root._pendingBrowse === device) {
                root._pendingBrowse = "";
                const path = root._storageRoot(device) || mountPoint;
                if (path)
                    Quickshell.execDetached(["xdg-open", path]);
            }
        }
        onMountChecked: (device, path, reachable) => root.mountChecked(device, path, reachable)
        onMountFailed: (device, error) => {
            root._setMountBusy(device, false);
            if (root._pendingBrowse === device)
                root._pendingBrowse = "";
            console.warn(lc, `Failed to change mount state for ${device}: ${error}`);
        }
        onPairingFailed: (device, error) => {
            console.warn(lc, `Pairing with ${device} failed: ${error}`);
            root.pairingFailed(device, error);
        }
    }

    Component {
        id: signalReaderComp

        Process {
            id: reader

            required property string deviceId

            running: true
            command: ["busctl", "--user", "--auto-start=no", "--json=short", "get-property", "org.kde.kdeconnect", `/modules/kdeconnect/devices/${deviceId}/connectivity_report`, "org.kde.kdeconnect.device.connectivity_report", "cellularNetworkType", "cellularNetworkStrength"]

            stdout: StdioCollector {
                id: output
            }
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

    Component {
        id: storeComp

        Settings {}
    }

    Component {
        id: commandComp

        Process {
            id: proc

            property var callback

            onExited: code => { // qmllint disable signal-handler-parameters
                Qt.callLater(() => {
                    proc.callback?.(code);
                    proc.destroy();
                });
            }
        }
    }

    LoggingCategory {
        id: lc

        name: "caelestia.qml.services.kdeconnect"
        defaultLogLevel: LoggingCategory.Info
    }
}
