import QtQuick
import Caelestia.I18n

// Listening, then the song, beside the notch or in the taskbar when the notch cannot show it
QtObject {
    readonly property string name: Tr.tr("Song recognition")
    readonly property bool shown: SongId.state !== "idle"
    readonly property bool urgent: SongId.calling
    readonly property url bubble: Qt.resolvedUrl("Bubble.qml")
    readonly property url bar: Qt.resolvedUrl("BarIcon.qml")
    readonly property url details: Qt.resolvedUrl("Details.qml")
}
