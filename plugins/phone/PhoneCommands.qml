pragma Singleton

import QtCore
import QtQuick
import Quickshell
import Caelestia.I18n

// What the phone can run on this computer. The KDE Connect app lists whatever is in the daemon's
// settings under Run command, so these are written there, beside any the user has added.
Singleton {
    id: root

    // Every key starts with this, which is how they are told apart from the user's own
    readonly property string prefix: "novae-"
    readonly property var commands: ({
            "novae-lock": {
                name: Tr.tr("Lock the computer"),
                command: "caelestia shell ipc lock lock"
            },
            "novae-dnd": {
                name: Tr.tr("Do not disturb"),
                command: "caelestia shell ipc notifs toggleDnd"
            },
            "novae-game-mode": {
                name: Tr.tr("Game mode"),
                command: "caelestia shell ipc gameMode toggle"
            },
            "novae-wallpaper": {
                name: Tr.tr("Random wallpaper"),
                command: "caelestia wallpaper random"
            },
            "novae-screenshot": {
                name: Tr.tr("Take a screenshot"),
                command: "caelestia screenshot"
            }
        })
    readonly property bool enabled: PhoneSettings.values.quickCommands

    function sync(): void {
        const given = Array.from(PhoneSettings.values.commandDevices);
        if (!enabled) {
            for (const id of given)
                write(id, false);
            if (given.length > 0)
                PhoneSettings.values.commandDevices = [];
            return;
        }

        const ids = KdeConnect.devices.map(d => d.id);
        for (const id of ids)
            write(id, true);
        const missing = ids.filter(id => !given.includes(id));
        if (missing.length > 0)
            PhoneSettings.values.commandDevices = given.concat(missing);
    }

    // Takes them back from every phone, for when the plugin is removed
    function clear(): void {
        for (const id of PhoneSettings.values.commandDevices)
            write(id, false);
        PhoneSettings.values.commandDevices = [];
    }

    function writeCaelestiaConnect(deviceId: string, on: bool): void {
        const dev = KdeConnect.allPaired.find(d => d.id === deviceId);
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

        if (JSON.stringify(next) !== JSON.stringify(current))
            KdeConnect.setRunCommands(deviceId, next);
    }

    function write(deviceId: string, on: bool): void {
        if (KdeConnect.usingCaelestiaConnect) {
            writeCaelestiaConnect(deviceId, on);
            return;
        }

        if (!/^\w+$/.test(deviceId))
            return;

        const store = storeComp.createObject(root, {
            location: `file://${Quickshell.env("XDG_CONFIG_HOME") || `${Quickshell.env("HOME")}/.config`}/kdeconnect/${deviceId}/kdeconnect_runcommand/config`
        });

        const text = root.decode(store.value("commands", ""));
        let current = {};
        try {
            current = text ? JSON.parse(text) : {};
        } catch (e) {
            // Not something to write over: the user's own commands may be in there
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
            // What the daemon's own settings page sends, for it to pass the new list to the phone
            Quickshell.execDetached(["busctl", "--user", "emit", `/kdeconnect/${deviceId}/kdeconnect_runcommand`, "org.kde.kdeconnect.config", "configChanged"]);
        }
        store.destroy();
    }

    // The daemon keeps the list as bytes, which arrive here as an ArrayBuffer
    function decode(value: var): string {
        if (typeof value === "string")
            return value;
        const bytes = new Uint8Array(value);
        let escaped = "";
        for (const byte of bytes)
            escaped += "%" + byte.toString(16).padStart(2, "0");
        return decodeURIComponent(escaped);
    }

    onEnabledChanged: sync()
    Component.onCompleted: sync()

    Connections {
        function onDevicesChanged(): void {
            root.sync();
        }

        function onActiveBackendChanged(): void {
            root.sync();
        }

        target: KdeConnect
    }

    Component {
        id: storeComp

        Settings {}
    }

    LoggingCategory {
        id: lc

        name: "caelestia.qml.plugins.phone.commands"
        defaultLogLevel: LoggingCategory.Info
    }
}
