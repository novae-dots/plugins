import QtQuick
import Caelestia.I18n

// Taskbar mark, hover popout, and notch bubble for paired phones (KDE Connect or Caelestia Connect)
QtObject {
    readonly property string name: Tr.tr("Phone")
    readonly property bool shown: PhoneSettings.values.showBarIcon && KdeConnect.barShown
    readonly property bool urgent: PhoneSettings.values.showBarIcon && KdeConnect.pairRequests.length > 0
    readonly property url bubble: Qt.resolvedUrl("Bubble.qml")
    readonly property url bar: Qt.resolvedUrl("BarIcon.qml")
    readonly property url details: Qt.resolvedUrl("Popout.qml")
}
