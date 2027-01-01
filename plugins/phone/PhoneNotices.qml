pragma Singleton

import QtQuick
import Quickshell
import Caelestia
import Caelestia.I18n

// Says so when something started from a place that closes on its own, such as the taskbar's popout,
// does not get going. The popout would be gone by the time the phone answers, and its message with it
Singleton {
    id: root

    // The phone a mirror or display was asked of from there, until it is up or has failed
    property string asked

    function watch(deviceId: string): void {
        asked = deviceId;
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

    Connections {
        function onDeviceIdChanged(): void {
            if (SecondScreen.isRunning(root.asked))
                root.asked = "";
        }

        target: SecondScreen
    }
}
