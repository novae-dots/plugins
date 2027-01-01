pragma Singleton

import Quickshell.Io
import qs.components.plugins

PluginSettings {
    property alias values: values

    plugin: "phone"

    JsonAdapter {
        id: values

        // Which daemon backend to talk to: "auto", "kdeconnect" or "caelestia-connect"
        property string backend: "auto"
        // Whether to show a phone icon and quick-action popout in the taskbar, and a bubble by the notch
        property bool showBarIcon: true
        property bool showNotchBubble: true
        // Whether the card in the utilities panel hides while no phone is in reach
        property bool autoHide: false
        // Whether the phone is offered a few things to run on this computer (PhoneCommands.qml), and the
        // phones that have been given them, so they can be taken back
        property bool quickCommands: false
        property list<string> commandDevices: []
        // Whether a phone can be used as another monitor (SecondScreen.qml), and which side of the
        // others it goes: "right", "left", "above" or "below"
        property bool secondScreen: false
        property string secondScreenSide: "right"
    }
}
