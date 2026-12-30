import QtQuick
import Quickshell
import Caelestia
import Caelestia.I18n
import qs.components.filedialog
import qs.services

// Typing the launcher's action prefix and phone lists what can be done with each phone in reach
Scope {
    id: root

    readonly property string command: "phone"
    readonly property string name: Tr.tr("Phone")
    readonly property string icon: "smartphone"
    readonly property string description: Tr.tr("Ring, mirror or send files to your phone")

    // The phone being connected to from here, which has nothing on screen to say it went wrong
    property string asked

    function opened(): void {
        Scrcpy.refresh();
    }

    function results(search: string): var {
        if (KdeConnect.devices.length === 0)
            return [
                {
                    name: Tr.tr("No phone connected"),
                    desc: KdeConnect.available ? Tr.tr("Pair one with the KDE Connect app") : (KdeConnect.usingCaelestiaConnect ? Tr.tr("Caelestia Connect is not running") : Tr.tr("KDE Connect is not running")),
                    icon: "mobile_off",
                    onClicked: list => list.screenState.launcher = false
                }
            ];

        const query = search.trim().toLowerCase();
        return [].concat(...KdeConnect.devices.map(d => actionsFor(d))).filter(a => a.name.toLowerCase().includes(query));
    }

    function actionsFor(device: var): var {
        const id = device.id;
        const item = (name, icon, run) => ({
                    name,
                    desc: device.name,
                    icon,
                    onClicked: list => {
                        list.screenState.launcher = false;
                        run();
                    }
                });

        const items = [
            item(Tr.tr("Ring"), "ring_volume", () => KdeConnect.ring(id, ok => {
                if (!ok)
                    Toaster.toast(Tr.tr("The phone did not respond"), "", "error", Toast.Error);
            })),
            item(Tr.tr("Send the clipboard"), "content_paste_go", () => KdeConnect.sendClipboard(id, ok => {
                if (!ok)
                    Toaster.toast(Tr.tr("The phone did not respond"), "", "error", Toast.Error);
            })),
            item(Tr.tr("Send files"), "upload_file", () => {
                picker.deviceId = id;
                picker.open();
            })
        ];

        if (KdeConnect.usingCaelestiaConnect && KdeConnect.hasApp)
            items.push(item(Tr.tr("Open Caelestia Connect"), "phonelink_setup", () => KdeConnect.openApp(["--device", id])));

        const shelved = Shelf.items.filter(i => !i.isDir).map(i => Shelf.uriFor(i.path));
        if (shelved.length > 0)
            items.push(item(Tr.tr("Send the shelf"), "inventory_2", () => KdeConnect.share(id, shelved)));

        if (Scrcpy.isRunning(id)) {
            items.push(item(Tr.tr("Stop mirroring"), "stop_screen_share", () => Scrcpy.stop(id)));
        } else if (Scrcpy.available) {
            items.push(item(Tr.tr("Mirror the screen"), "screen_share", () => {
                root.asked = id;
                Scrcpy.start(id);
            }));
            items.push(item(Tr.tr("Desktop mode"), "desktop_windows", () => {
                root.asked = id;
                Scrcpy.start(id, true);
            }));
        }

        if (SecondScreen.isRunning(id))
            items.push(item(Tr.tr("Stop using as a display"), "desktop_access_disabled", () => SecondScreen.stop()));
        else if (SecondScreen.available && SecondScreen.deviceId === "")
            items.push(item(Tr.tr("Use as a display"), "add_to_queue", () => {
                root.asked = id;
                SecondScreen.start(id);
            }));
        return items;
    }

    Connections {
        function onFailed(device: string, error: string): void {
            if (device !== root.asked)
                return;
            root.asked = "";
            Toaster.toast(Tr.tr("Couldn't connect to the phone"), error, "error", Toast.Error);
        }

        function onPairingRequired(device: string): void {
            if (device !== root.asked)
                return;
            root.asked = "";
            Toaster.toast(Tr.tr("Couldn't connect to the phone"), Tr.tr("Start it from the phone card once, to pair wireless debugging"), "phonelink_lock", Toast.Warning);
        }

        function onSessionsChanged(): void {
            if (Scrcpy.isRunning(root.asked))
                root.asked = "";
        }

        target: Scrcpy
    }

    FileDialog {
        id: picker

        property string deviceId

        title: Tr.tr("Send to phone")
        onAccepted: path => KdeConnect.share(deviceId, [Shelf.uriFor(path)])
    }
}
