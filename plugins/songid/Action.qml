import QtQuick
import Caelestia.I18n

// The launcher has a command of its own (Launcher.qml), with more to pick from
QtObject {
    readonly property string name: Tr.tr("Recognise a song")
    readonly property string icon: "music_cast"
    readonly property string description: Tr.tr("Find out what song is playing")
    readonly property list<string> places: ["menu", "utilities"]
    readonly property bool active: SongId.listening

    function run(screen: string): void {
        SongId.toggle();
    }
}
