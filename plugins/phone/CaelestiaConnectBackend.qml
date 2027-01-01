import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia.I18n

// Caelestia Connect backend: talks to caelestia-connectd over its Unix IPC socket,
// copies SFTP downloads via copy-download.py, and manages caelestia-connectd.service.
PhoneBackend {
    id: root

    backendId: "caelestia-connect"
    name: "Caelestia Connect"
    icon: "phonelink"

    property string appPath: ""
    hasApp: appPath !== ""

    readonly property string unitName: "caelestia-connectd.service"
    readonly property string socketPath: `${Quickshell.env("XDG_RUNTIME_DIR")}/caelestia-connect/ipc.sock`
    readonly property string downloadScript: decodeURIComponent(Qt.resolvedUrl("copy-download.py").toString().slice(7))

    property bool _wantActive: false
    property bool _startRequested: false
    property bool _startedByUs: false
    property bool _hadState: false
    // Started, and not connected to since
    property bool _starting: false
    property var _drops: []
    readonly property bool linkWanted: _wantActive || (passiveWatch && installed)

    property var _state: ({})
    property int _nextId: 1
    property var _callbacks: ({})
    property var _mountOps: ({})

    property bool _downloading: false
    property string _downloadDevice: ""
    property real _downloadProgress: 0
    property string _downloadDest: ""
    property bool _downloadCancelling: false

    live: ccSocket.connected
    available: ccSocket.connected && _state.devices !== undefined
    devices: (_state.devices ?? []).filter(d => d.paired && d.reachable).map(_normalizeDevice)
    pairedOffline: (_state.devices ?? []).filter(d => d.paired && !d.reachable).map(_normalizeDevice)
    unpairedDevices: (_state.devices ?? []).filter(d => !d.paired && d.reachable && !d.sameHost).map(_normalizeDevice)
    transfers: (_state.transfers ?? []).filter(t => t.state === "pending" || t.state === "running")
    downloading: _downloading
    downloadDevice: _downloadDevice
    downloadProgress: _downloadProgress

    function _normalizePairState(state: string): int {
        switch (state) {
        case "requested":
            return 1;
        case "requestedByPeer":
            return 2;
        case "paired":
            return 3;
        default:
            return 0;
        }
    }

    function _normalizeDevice(d: var): var {
        const st = d.state ?? {};
        const batt = st.battery ?? {};
        const conn = st.connectivity_report ?? {};
        return {
            id: d.id,
            name: d.name,
            type: d.type ?? "phone",
            paired: !!d.paired,
            reachable: !!d.reachable,
            pairState: _normalizePairState(d.pairState ?? ""),
            verificationKey: d.verificationKey ?? "",
            addresses: d.address ? [d.address] : [],
            batteryCharge: batt.charge ?? -1,
            batteryCharging: !!batt.charging,
            signalType: conn.networkType ?? "",
            signalStrength: conn.strength ?? -1,
            plugins: d.plugins ?? [],
            state: st
        };
    }

    function _command(args: list<string>, callback: var): void {
        const proc = commandComp.createObject(root, {
            command: args,
            callback
        });
        proc.running = true;
    }

    function _call(method: string, params: var, callback: var): void {
        if (!ccSocket.connected) {
            callback?.(null, Tr.tr("Service not running"));
            return;
        }
        const id = _nextId++;
        if (callback)
            _callbacks[id] = callback;
        ccSocket.write(JSON.stringify({
            id: id,
            method: method,
            params: params ?? {}
        }) + "\n");
        ccSocket.flush();
    }

    function _plugin(deviceId: string, pluginId: string, action: string, args: var, callback: var): void {
        _call("device.call", {
            device: deviceId,
            plugin: pluginId,
            action: action,
            args: args ?? {}
        }, callback);
    }

    function _handleLine(line: string): void {
        let msg;
        try {
            msg = JSON.parse(line);
        } catch (e) {
            return;
        }
        if (msg.event === "state") {
            root._state = msg.data ?? {};
            root._syncStateDerived();
        } else if (msg.id !== undefined) {
            if (msg.id === 0 && msg.result) {
                root._state = msg.result;
                root._syncStateDerived();
            }
            const cb = _callbacks[msg.id];
            if (cb) {
                delete _callbacks[msg.id];
                cb(msg.result, msg.error);
            }
        }
    }

    function _syncStateDerived(): void {
        syncMounts();
        const nextSignals = {};
        for (const device of devices) {
            if ((device.signalStrength ?? -1) >= 0)
                nextSignals[device.id] = {
                    type: device.signalType ?? "",
                    strength: device.signalStrength
                };
        }
        if (JSON.stringify(nextSignals) !== JSON.stringify(root.signals))
            root.signals = nextSignals;
    }

    function _ensureService(): void {
        if (_startRequested || !installed)
            return;
        _startRequested = true;
        _command(["systemctl", "--user", "is-active", "--quiet", unitName], activeCode => {
            if (!root._wantActive) {
                root._startRequested = false;
                return;
            }
            if (activeCode === 0) {
                // Possibly still shutting down after a crash: let the reconnect timer retry
                root._startRequested = false;
                return;
            }
            // Gone again before it could be connected to, which onAvailableChanged never sees
            if (root._starting && !root._countDrop()) {
                root._startRequested = false;
                return;
            }
            _command(["systemctl", "--user", "start", unitName], startCode => {
                if (startCode === 0) {
                    root._startedByUs = true;
                    root.managed = true;
                }
                if (startCode !== 0) {
                    root._startRequested = false;
                    root.failed = true;
                    console.warn(lc, "Failed to start caelestia-connectd");
                } else if (!root._wantActive) {
                    root._startRequested = false;
                    Quickshell.execDetached(["systemctl", "--user", "stop", root.unitName]);
                } else {
                    // Lets the reconnect timer look at it again if it does not come up
                    root._startRequested = false;
                    root._starting = true;
                    ccSocket.connected = false;
                    ccSocket.connected = true;
                }
            });
        });
    }

    // Notes that the daemon stopped by itself. False once it has done so too often to start it again
    function _countDrop(): bool {
        _starting = false;
        const now = Date.now();
        _drops = [..._drops.filter(t => now - t < 60000), now];
        if (_drops.length < 3)
            return true;
        console.warn(lc, "caelestia-connectd keeps stopping, giving up");
        failed = true;
        return false;
    }

    function _isPaired(deviceId: string): bool {
        return devices.some(d => d.id === deviceId);
    }

    function _isMountBusy(deviceId: string): bool {
        return mountBusy[deviceId] === true;
    }

    function _setMountBusy(deviceId: string, busy: bool): void {
        const next = Object.assign({}, mountBusy);
        next[deviceId] = busy;
        mountBusy = next;
    }

    // --- PhoneBackend contract ---
    function supports(device: var, feature: string): bool {
        return device?.plugins?.some(p => p.id === feature && p.loaded) ?? false;
    }

    function openApp(args: list<string>): void {
        if (!hasApp)
            return;
        Quickshell.execDetached([appPath, ...(args ?? [])]);
    }

    function probe(): void {
        probeProc.running = true;
    }

    function activate(): void {
        _wantActive = true;
        ccSocket.connected = linkWanted;
        // Do not gate on ccSocket.connected: setting it above flips true before the connect fails
        _ensureService();
        _syncStateDerived();
    }

    function deactivate(done: var): void {
        _wantActive = false;
        _startRequested = false;
        _starting = false;
        ccSocket.connected = linkWanted;
        // Switching backends: always stop, both daemons share the port
        if (installed) {
            _startedByUs = false;
            managed = false;
            _command(["systemctl", "--user", "stop", unitName], () => done?.());
        } else
            done?.();
    }

    function deactivateDetached(): void {
        _wantActive = false;
        _startRequested = false;
        _starting = false;
        ccSocket.connected = false;
        // Only stop what this plugin started
        if (installed && _startedByUs)
            Quickshell.execDetached(["systemctl", "--user", "stop", unitName]);
        _startedByUs = false;
        managed = false;
    }

    onAvailableChanged: {
        if (available) {
            _hadState = true;
            _starting = false;
            failed = false;
        } else if (_hadState) {
            // Daemon went away: try to bring it back, otherwise fall back to another backend. Not when it was
            // stopped on purpose, to switch to another one
            _hadState = false;
            if (_wantActive && _countDrop()) {
                _startRequested = false;
                _ensureService();
            }
        }
    }

    function resetFailure(): void {
        _drops = [];
        failed = false;
    }

    function startService(): void {
        _startRequested = false;
        _starting = false;
        _drops = [];
        failed = false;
        activate();
        ccReconnect.restart();
    }

    function refresh(): void {
        _call("refresh", {}, null);
    }

    function share(deviceId: string, urls: var): void {
        if (!_isPaired(deviceId) || !urls || urls.length === 0)
            return;
        const paths = Array.from(urls).map(u => String(u));
        _plugin(deviceId, "share", "share_files", {
            paths: paths
        }, (result, error) => {
            const count = typeof result === "number" ? result : paths.length;
            if (error || count <= 0) {
                const message = error ? String(error) : Tr.tr("There was nothing to send");
                console.warn(lc, `Failed to share with ${deviceId}: ${message}`);
                root.shareFailed(deviceId, message);
            } else {
                root.shared(deviceId, count);
            }
        });
    }

    function ring(deviceId: string, callback: var): void {
        if (!deviceId)
            return;
        _plugin(deviceId, "findmyphone", "ring", {}, (res, err) => callback?.(!err && res !== false));
    }

    function sendClipboard(deviceId: string, callback: var): void {
        if (!deviceId)
            return;
        _plugin(deviceId, "clipboard", "send_clipboard", {}, (res, err) => callback?.(!err && res !== false));
    }

    function ping(deviceId: string, callback: var): void {
        if (!deviceId)
            return;
        _plugin(deviceId, "ping", "ping", {}, (res, err) => callback?.(!err && res !== false));
    }

    function media(deviceId: string, action: string): void {
        if (!deviceId)
            return;
        _plugin(deviceId, "mprisremote", "media_action", {
            action: action
        }, null);
    }

    function browse(deviceId: string): void {
        if (deviceId)
            _plugin(deviceId, "sftp", "browse", {}, null);
    }

    function mount(deviceId: string): void {
        if (!_isPaired(deviceId) || _isMountBusy(deviceId))
            return;
        _mountOps[deviceId] = true;
        _setMountBusy(deviceId, true);
        _plugin(deviceId, "sftp", "mount", {}, (res, err) => {
            delete _mountOps[deviceId];
            if (err || res === false)
                console.warn(lc, `Failed to mount ${deviceId}: ${err || "mount failed"}`);
            root.syncMounts();
        });
    }

    function unmount(deviceId: string): void {
        if (!deviceId || _isMountBusy(deviceId))
            return;
        _mountOps[deviceId] = true;
        _setMountBusy(deviceId, true);
        _plugin(deviceId, "sftp", "unmount", {}, (_res, err) => {
            delete _mountOps[deviceId];
            if (err)
                console.warn(lc, `Failed to unmount ${deviceId}: ${err}`);
            root.syncMounts();
        });
    }

    function refreshMount(deviceId: string): void {
        if (deviceId)
            syncMounts();
    }

    function checkMount(deviceId: string, path: string): void {
        if (!deviceId || !path)
            return;
        _command(["timeout", "4", "test", "-r", path], code => {
            const ok = code === 0;
            if (!ok)
                unmount(deviceId);
            root.mountChecked(deviceId, path, ok);
        });
    }

    function syncMounts(): void {
        const nextMounts = {};
        const nextBusy = {};
        for (const dev of (_state.devices ?? [])) {
            if (!dev.paired || !dev.reachable)
                continue;
            const sftp = dev.state?.sftp;
            if (!sftp)
                continue;
            const dirs = {};
            for (const entry of (sftp.directories ?? [])) {
                if (entry?.path)
                    dirs[entry.path] = entry.name || entry.path;
            }
            if (sftp.mounted && Object.keys(dirs).length === 0 && sftp.mountPoint)
                dirs[sftp.mountPoint] = Tr.tr("All files");
            nextMounts[dev.id] = {
                mounted: !!sftp.mounted,
                mountPoint: sftp.mountPoint ?? "",
                directories: dirs
            };
            if (sftp.mounting || _mountOps[dev.id])
                nextBusy[dev.id] = true;
        }
        mounts = nextMounts;
        mountBusy = nextBusy;
    }

    function download(deviceId: string, sourcePath: string): void {
        if (!_isPaired(deviceId) || !sourcePath || _downloading)
            return;
        if (_isMountBusy(deviceId)) {
            downloadFailed(deviceId, Tr.tr("Phone storage is busy"));
            return;
        }
        downloadName = sourcePath.split("/").pop();
        _downloading = true;
        _downloadDevice = deviceId;
        _downloadProgress = 0;
        _downloadDest = "";
        _downloadCancelling = false;

        ccCopyProc.command = ["python3", "-u", root.downloadScript, sourcePath];
        ccCopyProc.running = true;
    }

    function cancelDownload(): void {
        if (!_downloading)
            return;
        _downloadCancelling = true;
        ccCopyProc.running = false;
        if (_downloadDest)
            Quickshell.execDetached(["rm", "-f", _downloadDest]);
        const dev = _downloadDevice;
        _downloading = false;
        _downloadDevice = "";
        _downloadProgress = 0;
        _downloadDest = "";
        downloadCancelled(dev);
    }

    function requestPairing(deviceId: string): void {
        if (!deviceId)
            return;
        _call("device.pair", {
            device: deviceId
        }, (_res, err) => {
            if (err)
                root.pairingFailed(deviceId, String(err));
        });
    }

    function acceptPairing(deviceId: string): void {
        if (!deviceId)
            return;
        _call("device.accept", {
            device: deviceId
        }, (_res, err) => {
            if (err)
                root.pairingFailed(deviceId, String(err));
        });
    }

    function cancelPairing(deviceId: string): void {
        if (!deviceId)
            return;
        _call("device.reject", {
            device: deviceId
        }, null);
    }

    function unpair(deviceId: string): void {
        if (!_isPaired(deviceId))
            return;
        if (downloading && downloadDevice === deviceId)
            cancelDownload();
        _call("device.unpair", {
            device: deviceId
        }, null);
    }

    function writeCommands(deviceId: string, prefix: string, commands: var, on: bool): void {
        const all = [...devices, ...pairedOffline];
        const dev = all.find(d => d.id === deviceId);
        const rc = dev?.plugins?.find(p => p.id === "runcommand");
        const current = rc?.values?.commands;
        if (!current || typeof current !== "object")
            return;

        const next = {};
        for (const key of Object.keys(current))
            if (!key.startsWith(prefix))
                next[key] = current[key];
        if (on)
            Object.assign(next, commands);

        if (JSON.stringify(next) !== JSON.stringify(current)) {
            _call("device.setPluginSetting", {
                device: deviceId,
                plugin: "runcommand",
                key: "commands",
                value: next
            }, null);
        }
    }

    onLinkWantedChanged: ccSocket.connected = linkWanted

    Process {
        id: probeProc

        command: ["sh", "-c", "cc_inst=0; (command -v caelestia-connectd >/dev/null 2>&1 || [ -x \"$HOME/.local/bin/caelestia-connectd\" ] || systemctl --user cat caelestia-connectd.service >/dev/null 2>&1) && cc_inst=1; cc_en=0; systemctl --user is-enabled --quiet caelestia-connectd.service 2>/dev/null && cc_en=1; app=$(command -v caelestia-connect 2>/dev/null || ([ -x \"$HOME/.local/bin/caelestia-connect\" ] && printf '%s' \"$HOME/.local/bin/caelestia-connect\")); printf '%s\\t%s\\t%s\\n' \"$cc_inst\" \"$cc_en\" \"$app\""]

        stdout: StdioCollector {
            onStreamFinished: {
                const parts = text.trim().split("\t");
                root.installed = parts[0] === "1";
                root.preferred = parts[1] === "1";
                root.appPath = (parts[2] ?? "").trim();
                root.probed = true;
            }
        }
    }

    Socket {
        id: ccSocket

        path: root.socketPath
        connected: false

        onConnectedChanged: {
            if (connected) {
                ccSocket.write(JSON.stringify({
                    id: 0,
                    method: "subscribe",
                    params: {}
                }) + "\n");
                ccSocket.flush();
            } else {
                const pending = root._callbacks;
                root._callbacks = {};
                for (const id of Object.keys(pending))
                    pending[id](null, Tr.tr("Service not running"));

                root._state = {};
                root._mountOps = {};
                root.mounts = {};
                root.mountBusy = {};
                root.signals = {};
            }
        }

        parser: SplitParser {
            onRead: data => root._handleLine(data)
        }
    }

    Timer {
        id: ccReconnect

        interval: 3000
        repeat: true
        running: root.linkWanted && !ccSocket.connected
        onTriggered: {
            ccSocket.connected = false;
            ccSocket.connected = true;
            if (root._wantActive && !root.failed)
                root._ensureService();
        }
    }

    Process {
        id: ccCopyProc

        stdout: SplitParser {
            onRead: line => {
                if (line.startsWith("DEST:")) {
                    root._downloadDest = line.slice(5);
                } else if (line.startsWith("PROG:")) {
                    const p = Number(line.slice(5));
                    if (!isNaN(p))
                        root._downloadProgress = Math.max(0, Math.min(1, p));
                } else if (line.startsWith("DONE:")) {
                    root._downloadDest = line.slice(5);
                }
            }
        }

        stderr: StdioCollector {
            id: ccCopyErr
        }

        onExited: code => { // qmllint disable signal-handler-parameters
            if (root._downloadCancelling)
                return;
            const dev = root._downloadDevice;
            const dest = root._downloadDest;
            root._downloading = false;
            root._downloadDevice = "";
            root._downloadProgress = 0;
            root._downloadDest = "";
            if (code === 0 && dest) {
                root.downloaded(dev, dest);
            } else {
                if (dest)
                    Quickshell.execDetached(["rm", "-f", dest]);
                root.downloadFailed(dev, ccCopyErr.text.trim() || Tr.tr("Download failed"));
            }
        }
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

        name: "caelestia.qml.services.caelestiaconnect"
        defaultLogLevel: LoggingCategory.Info
    }
}
