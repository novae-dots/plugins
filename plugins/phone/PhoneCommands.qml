pragma Singleton

import QtQuick
import Quickshell
import Caelestia.I18n

// What the phone can run on this computer. Each PhoneBackend writes these into its own store
// beside any commands the user has added.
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
                KdeConnect.writeCommands(id, prefix, commands, false);
            if (given.length > 0)
                PhoneSettings.values.commandDevices = [];
            return;
        }

        const ids = KdeConnect.devices.map(d => d.id);
        for (const id of ids)
            KdeConnect.writeCommands(id, prefix, commands, true);
        const missing = ids.filter(id => !given.includes(id));
        if (missing.length > 0)
            PhoneSettings.values.commandDevices = given.concat(missing);
    }

    // Takes them back from every phone, for when the plugin is removed
    function clear(): void {
        for (const id of PhoneSettings.values.commandDevices)
            KdeConnect.writeCommands(id, prefix, commands, false);
        PhoneSettings.values.commandDevices = [];
    }

    onEnabledChanged: sync()
    Component.onCompleted: sync()

    Connections {
        function onDevicesChanged(): void {
            root.sync();
        }

        function onActiveChanged(): void {
            root.sync();
        }

        target: KdeConnect
    }
}
