import QtQuick
import Caelestia.Config
import Caelestia.I18n

// Typing the launcher's action prefix and song offers what to listen to, and a page
// of the songs found before
QtObject {
    id: root

    readonly property string command: "song"
    readonly property string historyWord: "history "
    readonly property string name: Tr.tr("Recognise a song")
    readonly property string icon: "music_cast"
    readonly property string description: Tr.tr("Find out what song is playing")

    function opened(): void {
        SongId.check();
    }

    function entry(name: string, desc: string, icon: string, run: var): var {
        return {
            name,
            desc,
            icon,
            onClicked: list => {
                list.screenState.launcher = false;
                run();
            }
        };
    }

    // An entry that stays in the launcher and types what comes after the command instead
    function page(name: string, desc: string, icon: string, text: string): var {
        return {
            name,
            desc,
            icon,
            onClicked: list => list.search.text = `${GlobalConfig.launcher.actionPrefix}${root.command} ${text}`
        };
    }

    function matching(entries: var, search: string): var {
        const query = search.trim().toLowerCase();
        return entries.filter(e => `${e.name} ${e.desc}`.toLowerCase().includes(query));
    }

    function previous(search: string): var {
        const songs = SongId.history.map(song => root.entry(song.title, [song.artist, song.album].filter(t => t).join(" · "), "music_note", () => SongId.open(song)));
        const back = search.trim() ? [] : [root.page(Tr.tr("Back"), songs.length > 0 ? Tr.tr("Listen to another song") : Tr.tr("No songs found yet"), "arrow_back", "")];
        return [...back, ...root.matching(songs, search)];
    }

    function results(search: string): var {
        if (search.startsWith(root.historyWord))
            return root.previous(search.slice(root.historyWord.length));
        if (SongId.checked && !SongId.installed)
            return [root.entry(Tr.tr("SongRec is not installed"), Tr.tr("Install the songrec package to recognise songs"), "error", () => {}), ...root.previousPage()];

        const sources = SongId.listening ? [root.entry(Tr.tr("Stop listening"), "", "stop_circle", () => SongId.dismiss())] : [
            root.entry(Tr.tr("Listen to this computer"), Tr.tr("Whatever is coming out of the speakers or headphones"), "speaker", () => SongId.listen("computer")),
            root.entry(Tr.tr("Listen to the microphone"), Tr.tr("A song playing around you"), "mic", () => SongId.listen("microphone"))
        ];
        return root.matching([...sources, ...root.previousPage()], search);
    }

    function previousPage(): var {
        return SongId.history.length > 0 ? [root.page(Tr.tr("Previous songs"), Tr.tr("The last songs it found"), "history", root.historyWord)] : [];
    }
}
