pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia.I18n
import Caelestia.Services
import qs.components.filedialog
import qs.services

// Unified bridge to either kdeconnectd (D-Bus via C++ KdeConnectDaemon) or caelestia-connectd
// (over its Unix IPC socket). The active backend is picked automatically or chosen in Settings.
Singleton {
    id: root

    // Values of a device's pairState, matching KDE Connect's PairState
    readonly property int pairNotPaired: 0
    readonly property int pairRequested: 1
    readonly property int pairRequestedByPeer: 2
    readonly property int pairPaired: 3

    // Detection state populated by probeProc
    property bool probed: false
    property bool ccInstalled: false
    property bool ccEnabled: false
    property bool ccRunning: false
    property bool kdeInstalled: false
    property string ccAppPath: ""
    readonly property bool hasApp: ccAppPath !== ""

    // Resolved active backend: "kdeconnect" or "caelestia-connect"
    readonly property string activeBackend: {
        const pref = PhoneSettings.values.backend;
        if (pref === "caelestia-connect")
            return "caelestia-connect";
        if (pref === "kdeconnect")
            return "kdeconnect";
        if (ccSocket.connected || ccRunning)
            return "caelestia-connect";
        if (daemon.available)
            return "kdeconnect";
        if (ccInstalled && (ccEnabled || !kdeInstalled))
            return "caelestia-connect";
        return "kdeconnect";
    }
    readonly property bool usingCaelestiaConnect: activeBackend === "caelestia-connect"

    // --- Caelestia Connect IPC state ---
    readonly property string ccSocketPath: `${Quickshell.env("XDG_RUNTIME_DIR")}/caelestia-connect/ipc.sock`
    property var ccState: ({})
    readonly property bool ccAvailable: ccSocket.connected && ccState.devices !== undefined
    property int _ccNextId: 1
    property var _ccCallbacks: ({})
    property bool _ccStartRequested: false

    // Async download state for caelestia-connect SFTP downloads
    property bool _ccDownloading: false
    property string _ccDownloadDevice: ""
    property real _ccDownloadProgress: 0
    property string _ccDownloadDest: ""
    property bool _ccDownloadCancelling: false

    // --- Unified public properties ---
    readonly property bool available: usingCaelestiaConnect ? ccAvailable : daemon.available

    // Paired & reachable devices, normalized to the shape expected by all UI components
    readonly property var devices: {
        if (usingCaelestiaConnect)
            return (ccState.devices ?? []).filter(d => d.paired && d.reachable).map(normalizeCcDevice);
        return daemon.devices.filter(d => d.paired);
    }

    // Paired but currently unreachable devices (live on caelestia-connect; empty on kdeconnect)
    readonly property var pairedOffline: {
        if (!usingCaelestiaConnect)
            return [];
        return (ccState.devices ?? []).filter(d => d.paired && !d.reachable).map(normalizeCcDevice);
    }

    readonly property var allPaired: [...devices, ...pairedOffline]

    // Reachable devices which are not paired yet, including ones with a pairing request
    readonly property var unpairedDevices: {
        if (usingCaelestiaConnect)
            return (ccState.devices ?? []).filter(d => !d.paired && d.reachable && !d.sameHost).map(normalizeCcDevice);
        return daemon.devices.filter(d => !d.paired);
    }

    readonly property var pairRequests: unpairedDevices.filter(d => (d.pairState ?? pairNotPaired) === pairRequestedByPeer)

    readonly property var primary: devices[0] ?? pairedOffline[0] ?? null

    // Active file transfers (caelestia-connect uploads/downloads, or active SFTP download)
    readonly property var transfers: {
        if (usingCaelestiaConnect)
            return (ccState.transfers ?? []).filter(t => t.state === "pending" || t.state === "running");
        if (daemon.downloading)
            return [{
                    direction: "download",
                    filename: root.downloadName || Tr.tr("File"),
                    bytes: Math.round(daemon.downloadProgress * 100),
                    total: 100
                }];
        return [];
    }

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

    readonly property bool downloading: usingCaelestiaConnect ? _ccDownloading : daemon.downloading
    readonly property string downloadDevice: usingCaelestiaConnect ? _ccDownloadDevice : daemon.downloadDevice
    readonly property real downloadProgress: usingCaelestiaConnect ? _ccDownloadProgress : daemon.downloadProgress
    // Kept here rather than in the UI, which is recreated whenever utilities reopens
    property string downloadName

    // Shown in the taskbar / notch when at least one device is paired or wants to pair
    readonly property bool barShown: available && (allPaired.length > 0 || pairRequests.length > 0)

    // The shell runs kdeconnectd as this systemd user unit, so the daemon outlives
    // shell restarts and can be told apart from one started elsewhere
    readonly property string unitName: "caelestia-kdeconnect"
    // Set by Service.qml while the plugin is installed, so that is what runs the daemon.
    // A daemon started elsewhere is left alone, which is what makes the card usable
    // with KDE Connect already running.
    property bool runDaemon
    // Whether the running kdeconnectd daemon is the shell's own unit
    property bool managed
    // True while the daemon is being started or stopped
    property bool daemonBusy
    // The setting changed while busy, so sync again afterwards
    property bool syncPending

    // Keyed by device id: { mounted, mountPoint, directories }
    property var mounts: ({})
    property var mountBusy: ({})
    // Local in-flight mount/unmount RPCs on caelestia-connect (distinct from daemon sftp.mounting)
    property var _ccMountOps: ({})
    // Device waiting to open in the file manager once mounted (KDE Connect browse)
    property string _pendingBrowse: ""

    signal shared(string device, int count)
    signal shareFailed(string device, string error)
    signal downloaded(string device, string destinationPath)
    signal downloadFailed(string device, string error)
    signal downloadCancelled(string device)
    signal mountChecked(string device, string path, bool reachable)
    signal pairingFailed(string device, string error)

    function normalizeCcPairState(state: string): int {
        switch (state) {
        case "requested":
            return pairRequested;
        case "requestedByPeer":
            return pairRequestedByPeer;
        case "paired":
            return pairPaired;
        default:
            return pairNotPaired;
        }
    }

    function normalizeCcDevice(d: var): var {
        const st = d.state ?? {};
        const batt = st.battery ?? {};
        const conn = st.connectivity_report ?? {};
        return {
            id: d.id,
            name: d.name,
            type: d.type ?? "phone",
            paired: !!d.paired,
            reachable: !!d.reachable,
            pairState: normalizeCcPairState(d.pairState ?? ""),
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

    function isReachable(device: var): bool {
        return !!device && (device.reachable ?? true);
    }

    function ccLoaded(device: var, pluginId: string): bool {
        return device?.plugins?.some(p => p.id === pluginId && p.loaded) ?? false;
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

    function ccCall(method: string, params: var, callback: var): void {
        if (!ccSocket.connected) {
            callback?.(null, Tr.tr("Service not running"));
            return;
        }
        const id = _ccNextId++;
        if (callback)
            _ccCallbacks[id] = callback;
        ccSocket.write(JSON.stringify({
            id: id,
            method: method,
            params: params ?? {}
        }) + "\n");
        ccSocket.flush();
    }

    function ccPlugin(deviceId: string, pluginId: string, action: string, args: var, callback: var): void {
        ccCall("device.call", {
            device: deviceId,
            plugin: pluginId,
            action: action,
            args: args ?? {}
        }, callback);
    }

    function refresh(): void {
        if (usingCaelestiaConnect)
            ccCall("refresh", {}, null);
        else
            daemon.refresh();
    }

    function isPaired(deviceId: string): bool {
        return devices.some(d => d.id === deviceId);
    }

    function share(deviceId: string, urls: var): void {
        if (!isPaired(deviceId) || !urls || urls.length === 0)
            return;

        if (usingCaelestiaConnect) {
            const paths = Array.from(urls).map(u => String(u));
            ccPlugin(deviceId, "share", "share_files", {
                paths: paths
            }, (result, error) => {
                if (error) {
                    console.warn(lc, `Failed to share with ${deviceId}: ${error}`);
                    root.shareFailed(deviceId, String(error));
                } else {
                    root.shared(deviceId, Number(result) || paths.length);
                }
            });
            return;
        }

        daemon.share(deviceId, urls);
    }

    function ring(deviceId: string, callback: var): void {
        if (!deviceId)
            return;
        if (usingCaelestiaConnect) {
            ccPlugin(deviceId, "findmyphone", "ring", {}, (_res, err) => callback?.(!err));
        } else {
            command(["kdeconnect-cli", "-d", deviceId, "--ring"], code => callback?.(code === 0));
        }
    }

    function sendClipboard(deviceId: string, callback: var): void {
        if (!deviceId)
            return;
        if (usingCaelestiaConnect) {
            ccPlugin(deviceId, "clipboard", "send_clipboard", {}, (_res, err) => callback?.(!err));
        } else {
            command(["kdeconnect-cli", "-d", deviceId, "--send-clipboard"], code => callback?.(code === 0));
        }
    }

    function ping(deviceId: string, callback: var): void {
        if (!deviceId)
            return;
        if (usingCaelestiaConnect) {
            ccPlugin(deviceId, "ping", "ping", {}, (_res, err) => callback?.(!err));
        } else {
            command(["kdeconnect-cli", "-d", deviceId, "--ping"], code => callback?.(code === 0));
        }
    }

    function media(deviceId: string, action: string): void {
        if (!usingCaelestiaConnect || !deviceId)
            return;
        ccPlugin(deviceId, "mprisremote", "media_action", {
            action: action
        }, null);
    }

    function browse(deviceId: string): void {
        if (!deviceId)
            return;
        if (usingCaelestiaConnect) {
            ccPlugin(deviceId, "sftp", "browse", {}, null);
            return;
        }
        if (isMounted(deviceId)) {
            const path = storageRoot(deviceId) || mountPoint(deviceId);
            if (path)
                Quickshell.execDetached(["xdg-open", path]);
        } else {
            _pendingBrowse = deviceId;
            mount(deviceId);
        }
    }

    function pickAndShare(deviceId: string): void {
        if (!isPaired(deviceId))
            return;
        sharePicker.deviceId = deviceId;
        sharePicker.open();
    }

    function openApp(args: list<string>): void {
        if (!hasApp)
            return;
        Quickshell.execDetached([ccAppPath, ...(args ?? [])]);
    }

    function setRunCommands(deviceId: string, commandsDict: var): void {
        if (!usingCaelestiaConnect || !deviceId)
            return;
        ccCall("device.setPluginSetting", {
            device: deviceId,
            plugin: "runcommand",
            key: "commands",
            value: commandsDict
        }, null);
    }

    function download(deviceId: string, sourcePath: string): void {
        if (!isPaired(deviceId) || !sourcePath)
            return;

        // The storage may disappear under the copy while it is being unmounted
        if (isMountBusy(deviceId)) {
            downloadFailed(deviceId, Tr.tr("Phone storage is busy"));
            return;
        }

        downloadName = sourcePath.split("/").pop();

        if (!usingCaelestiaConnect) {
            daemon.download(deviceId, sourcePath);
            return;
        }

        if (_ccDownloading)
            return;

        _ccDownloading = true;
        _ccDownloadDevice = deviceId;
        _ccDownloadProgress = 0;
        _ccDownloadDest = "";
        _ccDownloadCancelling = false;

        ccCopyProc.command = ["python3", "-u", "-c", "import os, pathlib, sys; src = pathlib.Path(sys.argv[1]); d = pathlib.Path(os.environ.get('XDG_DOWNLOAD_DIR') or pathlib.Path.home() / 'Downloads'); d.mkdir(parents=True, exist_ok=True); dst = d / src.name; stem, suf, n = dst.stem, dst.suffix, 1\nwhile dst.exists(): dst = d / f'{stem} ({n}){suf}'; n += 1\ntotal = src.stat().st_size; copied = 0; print('DEST:' + str(dst), flush=True)\nwith open(src, 'rb') as fi, open(dst, 'wb') as fo:\n while True:\n  buf = fi.read(262144)\n  if not buf: break\n  fo.write(buf); copied += len(buf)\n  print('PROG:' + (str(copied / total) if total > 0 else '1.0'), flush=True)\nprint('DONE:' + str(dst), flush=True)", sourcePath];
        ccCopyProc.running = true;
    }

    function cancelDownload(): void {
        if (!usingCaelestiaConnect) {
            daemon.cancelDownload();
            return;
        }
        if (!_ccDownloading)
            return;
        _ccDownloadCancelling = true;
        ccCopyProc.running = false;
        if (_ccDownloadDest)
            Quickshell.execDetached(["rm", "-f", _ccDownloadDest]);
        const dev = _ccDownloadDevice;
        _ccDownloading = false;
        _ccDownloadDevice = "";
        _ccDownloadProgress = 0;
        _ccDownloadDest = "";
        downloadCancelled(dev);
    }

    function mount(deviceId: string): void {
        if (!isPaired(deviceId) || isMountBusy(deviceId))
            return;

        if (usingCaelestiaConnect) {
            _ccMountOps[deviceId] = true;
            setMountBusy(deviceId, true);
            ccPlugin(deviceId, "sftp", "mount", {}, (res, err) => {
                delete _ccMountOps[deviceId];
                if (err || res === false)
                    console.warn(lc, `Failed to mount ${deviceId}: ${err || "mount failed"}`);
                syncCcMounts();
            });
        } else {
            setMountBusy(deviceId, true);
            daemon.mount(deviceId);
        }
    }

    function unmount(deviceId: string): void {
        if (!deviceId || isMountBusy(deviceId))
            return;

        if (usingCaelestiaConnect) {
            _ccMountOps[deviceId] = true;
            setMountBusy(deviceId, true);
            ccPlugin(deviceId, "sftp", "unmount", {}, (_res, err) => {
                delete _ccMountOps[deviceId];
                if (err)
                    console.warn(lc, `Failed to unmount ${deviceId}: ${err}`);
                syncCcMounts();
            });
        } else {
            setMountBusy(deviceId, true);
            daemon.unmount(deviceId);
        }
    }

    function refreshMount(deviceId: string): void {
        if (!deviceId)
            return;
        if (usingCaelestiaConnect)
            syncCcMounts();
        else
            daemon.refreshMount(deviceId);
    }

    // Checks that the mounted storage still responds, without blocking the UI.
    // A dead mount is unmounted, so check before touching the filesystem.
    function checkMount(deviceId: string, path: string): void {
        if (!deviceId || !path)
            return;
        if (!usingCaelestiaConnect) {
            daemon.checkMount(deviceId, path);
            return;
        }
        command(["timeout", "4", "test", "-r", path], code => {
            const ok = code === 0;
            if (!ok)
                unmount(deviceId);
            root.mountChecked(deviceId, path, ok);
        });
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

    // The shortest directory is the storage root, the others are inside it
    function storageRoot(deviceId: string): string {
        return Object.keys(directories(deviceId)).sort((a, b) => a.length - b.length)[0] ?? "";
    }

    function setMountBusy(deviceId: string, busy: bool): void {
        const next = Object.assign({}, mountBusy);
        next[deviceId] = busy;
        mountBusy = next;
    }

    function setMountState(deviceId: string, mounted: bool, mountPoint: string, directories: var): void {
        const next = Object.assign({}, mounts);
        next[deviceId] = {
            mounted,
            mountPoint,
            directories
        };
        mounts = next;
    }

    // Sends a pairing request, which the device has to accept
    function requestPairing(deviceId: string): void {
        if (!deviceId)
            return;
        if (usingCaelestiaConnect) {
            ccCall("device.pair", {
                device: deviceId
            }, (_res, err) => {
                if (err)
                    root.pairingFailed(deviceId, String(err));
            });
        } else {
            daemon.requestPairing(deviceId);
        }
    }

    // Accepts a pairing request the device sent
    function acceptPairing(deviceId: string): void {
        if (!deviceId)
            return;
        if (usingCaelestiaConnect) {
            ccCall("device.accept", {
                device: deviceId
            }, (_res, err) => {
                if (err)
                    root.pairingFailed(deviceId, String(err));
            });
        } else {
            daemon.acceptPairing(deviceId);
        }
    }

    // Rejects a pairing request the device sent, or cancels one we sent
    function cancelPairing(deviceId: string): void {
        if (!deviceId)
            return;
        if (usingCaelestiaConnect) {
            ccCall("device.reject", {
                device: deviceId
            }, null);
        } else {
            daemon.cancelPairing(deviceId);
        }
    }

    function unpair(deviceId: string): void {
        if (!isPaired(deviceId))
            return;

        // Unpairing unloads the SFTP plugin, which unmounts the storage under the copy
        if (downloading && downloadDevice === deviceId)
            cancelDownload();

        if (usingCaelestiaConnect) {
            ccCall("device.unpair", {
                device: deviceId
            }, null);
        } else {
            daemon.unpair(deviceId);
        }
    }

    function startService(): void {
        if (usingCaelestiaConnect) {
            Quickshell.execDetached(["systemctl", "--user", "start", "caelestia-connectd.service"]);
            ccReconnect.restart();
        } else {
            syncDaemon();
        }
    }

    function command(args: list<string>, callback: var): void {
        const proc = commandComp.createObject(root, {
            command: args,
            callback
        });
        proc.running = true;
    }

    function checkManaged(): void {
        command(["systemctl", "--user", "is-active", "--quiet", unitName], code => managed = code === 0);
    }

    function finishSync(): void {
        daemonBusy = false;
        checkManaged();

        if (syncPending) {
            syncPending = false;
            syncDaemon();
        }
    }

    // Starts or stops our managed kdeconnectd unit to match the active backend and setting.
    // Never starts kdeconnectd when caelestia-connect is selected or detected.
    function syncDaemon(): void {
        if (!probed && runDaemon)
            return;
        if (daemonBusy) {
            syncPending = true;
            return;
        }

        const wantKde = runDaemon && !usingCaelestiaConnect;
        const wantCc = runDaemon && usingCaelestiaConnect;

        if (wantCc) {
            if (!ccSocket.connected)
                ccSocket.connected = true;
            if (!ccSocket.connected && ccInstalled && !_ccStartRequested) {
                _ccStartRequested = true;
                Quickshell.execDetached(["systemctl", "--user", "start", "caelestia-connectd.service"]);
            }
        } else {
            ccSocket.connected = false;
        }

        daemonBusy = true;
        command(["systemctl", "--user", "is-active", "--quiet", unitName], unitCode => {
            managed = unitCode === 0;

            if (wantKde && !managed) {
                // A daemon started elsewhere is left alone instead of starting a second one
                command(["busctl", "--user", "status", "org.kde.kdeconnect"], busCode => {
                    if (busCode === 0) {
                        finishSync();
                        return;
                    }

                    command(["systemd-run", "--user", `--unit=${unitName}`, "--collect", "--quiet", "kdeconnectd"], startCode => {
                        if (startCode !== 0)
                            console.warn(lc, "Failed to start kdeconnectd");
                        finishSync();
                    });
                });
            } else if (!wantKde && managed) {
                command(["systemctl", "--user", "stop", unitName], stopCode => {
                    if (stopCode !== 0)
                        console.warn(lc, "Failed to stop kdeconnectd");
                    finishSync();
                });
            } else {
                finishSync();
            }
        });
    }

    function syncCcMounts(): void {
        const nextMounts = {};
        const nextBusy = {};
        for (const dev of (ccState.devices ?? [])) {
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
            if (sftp.mounting || _ccMountOps[dev.id])
                nextBusy[dev.id] = true;
        }
        mounts = nextMounts;
        mountBusy = nextBusy;
    }

    function syncMounts(): void {
        if (usingCaelestiaConnect) {
            syncCcMounts();
            return;
        }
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

    function _handleCcLine(line: string): void {
        let msg;
        try {
            msg = JSON.parse(line);
        } catch (e) {
            return;
        }
        if (msg.event === "state") {
            root.ccState = msg.data ?? {};
            if (root.usingCaelestiaConnect)
                root.syncCcMounts();
        } else if (msg.id !== undefined) {
            if (msg.id === 0 && msg.result) {
                root.ccState = msg.result;
                if (root.usingCaelestiaConnect)
                    root.syncCcMounts();
            }
            const cb = _ccCallbacks[msg.id];
            if (cb) {
                delete _ccCallbacks[msg.id];
                cb(msg.result, msg.error);
            }
        }
    }

    Component.onCompleted: probeProc.running = true
    onRunDaemonChanged: {
        if (runDaemon && !probed)
            probeProc.running = true;
        else
            syncDaemon();
    }
    onActiveBackendChanged: {
        mounts = {};
        mountBusy = {};
        syncDaemon();
        syncMounts();
    }

    // Detects which backends and binaries are present before auto-starting any daemon
    Process {
        id: probeProc

        command: ["sh", "-c", "cc_inst=0; (command -v caelestia-connectd >/dev/null 2>&1 || [ -x \"$HOME/.local/bin/caelestia-connectd\" ] || systemctl --user cat caelestia-connectd.service >/dev/null 2>&1) && cc_inst=1; cc_en=0; systemctl --user is-enabled --quiet caelestia-connectd.service 2>/dev/null && cc_en=1; cc_run=0; ([ -S \"${XDG_RUNTIME_DIR}/caelestia-connect/ipc.sock\" ] || systemctl --user is-active --quiet caelestia-connectd.service 2>/dev/null) && cc_run=1; kde_inst=0; (command -v kdeconnectd >/dev/null 2>&1 || [ -x /usr/lib/kdeconnectd ]) && kde_inst=1; app=$(command -v caelestia-connect 2>/dev/null || ([ -x \"$HOME/.local/bin/caelestia-connect\" ] && printf '%s' \"$HOME/.local/bin/caelestia-connect\")); printf '%s\\t%s\\t%s\\t%s\\t%s\\n' \"$cc_inst\" \"$cc_en\" \"$cc_run\" \"$kde_inst\" \"$app\""]

        stdout: StdioCollector {
            onStreamFinished: {
                const parts = text.trim().split("\t");
                root.ccInstalled = parts[0] === "1";
                root.ccEnabled = parts[1] === "1";
                root.ccRunning = parts[2] === "1";
                root.kdeInstalled = parts[3] === "1";
                root.ccAppPath = (parts[4] ?? "").trim();
                root.probed = true;
                root.syncDaemon();
                root.syncMounts();
            }
        }
    }

    Socket {
        id: ccSocket

        path: root.ccSocketPath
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
                root.ccState = {};
                root._ccCallbacks = {};
                root._ccMountOps = {};
                if (root.usingCaelestiaConnect) {
                    root.mounts = {};
                    root.mountBusy = {};
                }
            }
        }

        parser: SplitParser {
            onRead: data => root._handleCcLine(data)
        }
    }

    Timer {
        id: ccReconnect

        interval: 3000
        repeat: true
        running: root.runDaemon && root.usingCaelestiaConnect && !ccSocket.connected
        onTriggered: {
            ccSocket.connected = false;
            ccSocket.connected = true;
        }
    }

    Process {
        id: ccCopyProc

        stdout: SplitParser {
            onRead: line => {
                if (line.startsWith("DEST:")) {
                    root._ccDownloadDest = line.slice(5);
                } else if (line.startsWith("PROG:")) {
                    const p = Number(line.slice(5));
                    if (!isNaN(p))
                        root._ccDownloadProgress = Math.max(0, Math.min(1, p));
                } else if (line.startsWith("DONE:")) {
                    root._ccDownloadDest = line.slice(5);
                }
            }
        }

        stderr: StdioCollector {
            id: ccCopyErr
        }

        onExited: code => { // qmllint disable signal-handler-parameters
            if (root._ccDownloadCancelling)
                return;
            const dev = root._ccDownloadDevice;
            const dest = root._ccDownloadDest;
            root._ccDownloading = false;
            root._ccDownloadDevice = "";
            root._ccDownloadProgress = 0;
            root._ccDownloadDest = "";
            if (code === 0 && dest)
                root.downloaded(dev, dest);
            else
                root.downloadFailed(dev, ccCopyErr.text.trim() || Tr.tr("Download failed"));
        }
    }

    KdeConnectDaemon {
        id: daemon

        // Whoever started or stopped the daemon, find out whether it is ours
        onAvailableChanged: root.checkManaged()
        onDevicesChanged: if (!root.usingCaelestiaConnect)
            root.syncMounts()
        onShared: (device, count) => {
            if (!root.usingCaelestiaConnect)
                root.shared(device, count);
        }
        onShareFailed: (device, error) => {
            if (!root.usingCaelestiaConnect) {
                console.warn(lc, `Failed to share with ${device}: ${error}`);
                root.shareFailed(device, error);
            }
        }
        onDownloaded: (device, destinationPath) => {
            if (!root.usingCaelestiaConnect)
                root.downloaded(device, destinationPath);
        }
        onDownloadFailed: (device, error) => {
            if (!root.usingCaelestiaConnect) {
                console.warn(lc, `Failed to download from ${device}: ${error}`);
                root.downloadFailed(device, error);
            }
        }
        onDownloadCancelled: device => {
            if (!root.usingCaelestiaConnect)
                root.downloadCancelled(device);
        }
        onMountStateChanged: (device, mounted, mountPoint, directories) => {
            if (!root.usingCaelestiaConnect) {
                root.setMountBusy(device, false);
                root.setMountState(device, mounted, mountPoint, directories);
                if (mounted && root._pendingBrowse === device) {
                    root._pendingBrowse = "";
                    const path = root.storageRoot(device) || mountPoint;
                    if (path)
                        Quickshell.execDetached(["xdg-open", path]);
                }
            }
        }
        onMountChecked: (device, path, reachable) => {
            if (!root.usingCaelestiaConnect)
                root.mountChecked(device, path, reachable);
        }
        onMountFailed: (device, error) => {
            if (!root.usingCaelestiaConnect) {
                root.setMountBusy(device, false);
                if (root._pendingBrowse === device)
                    root._pendingBrowse = "";
                console.warn(lc, `Failed to change mount state for ${device}: ${error}`);
            }
        }
        onPairingFailed: (device, error) => {
            if (!root.usingCaelestiaConnect) {
                console.warn(lc, `Pairing with ${device} failed: ${error}`);
                root.pairingFailed(device, error);
            }
        }
    }

    FileDialog {
        id: sharePicker

        property string deviceId

        title: Tr.tr("Send to phone")
        onAccepted: path => root.share(deviceId, [Shelf.uriFor(path)])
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
