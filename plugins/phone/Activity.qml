import QtQuick
import Caelestia.I18n

// Taskbar mark, hover popout, and notch bubble for paired phones (KDE Connect or Caelestia Connect)
QtObject {
    readonly property string name: Tr.tr("Phone")
    readonly property bool shown: (PhoneSettings.values.showBarIcon || PhoneSettings.values.showNotchBubble) && KdeConnect.barShown
    readonly property bool urgent: PhoneSettings.values.showNotchBubble && KdeConnect.pairRequests.length > 0
    // The shell leaves it out of whichever of the two has no file
    readonly property url bubble: PhoneSettings.values.showNotchBubble ? Qt.resolvedUrl("Bubble.qml") : ""
    readonly property url bar: PhoneSettings.values.showBarIcon ? Qt.resolvedUrl("BarIcon.qml") : ""
    readonly property url details: Qt.resolvedUrl("Popout.qml")
}
