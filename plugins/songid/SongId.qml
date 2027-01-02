pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia.I18n
import qs.services
import qs.utils

// Listens for a song and keeps what it found. The listening is SongRec's (https://github.com/marin-m/SongRec),
// which asks Shazam about a fingerprint of the sound every ten seconds until there is an answer, and would go
// on forever without one, so it is stopped here
Singleton {
    id: root

    // "idle", "listening", "found" or "failed"
    property string state: "idle"
    // The song just found, as { title, artist, album, art, url, at }
    property var song: null
    property string errorText
    property string errorHint
    // Whether it is the microphone being listened to, rather than what the computer is playing
    property bool microphone
    // Whether the notch is being asked to come down: as it starts, and with the result
    readonly property bool calling: callTimer.running
    readonly property bool listening: state === "listening"

    // The two lines that say all this, in the notch and the taskbar's panel
    readonly property string headline: state === "found" ? song?.title ?? "" : state === "failed" ? errorText : Tr.tr("Listening…")
    readonly property string detail: state === "found" ? [song?.artist, song?.album].filter(t => t).join(" · ") : state !== "listening" ? errorHint : microphone ? Tr.tr("To the microphone") : Tr.tr("To this computer")

    // Whether SongRec is installed, and whether that has been looked at yet
    property bool installed
    property bool checked

    // Found before, newest first
    property var history: []
    readonly property int historyLimit: 10
    // Long enough for SongRec to ask twice
    readonly property int patience: 26000

    readonly property var sites: [
        {
            id: "youtube",
            name: "YouTube",
            search: "https://www.youtube.com/results?search_query="
        },
        {
            id: "ytmusic",
            name: "YouTube Music",
            search: "https://music.youtube.com/search?q="
        },
        {
            id: "spotify",
            name: "Spotify",
            search: "https://open.spotify.com/search/"
        },
        {
            id: "shazam",
            name: "Shazam",
            search: ""
        }
    ]

    function toggle(): void {
        if (root.listening)
            root.dismiss();
        else
            root.listen(SongIdSettings.values.source);
    }

    // Takes "auto", "computer" or "microphone"
    function listen(source: string): void {
        if (proc.running)
            return;

        root.song = null;
        root.errorText = "";
        root.errorHint = "";
        root.microphone = source === "microphone" || (source !== "computer" && !root.somethingPlaying());

        const node = root.microphone ? Audio.source : Audio.sink;
        if (!node) {
            root.fail(root.microphone ? Tr.tr("There is no microphone") : Tr.tr("There is no audio output"), "");
            return;
        }
        if (root.microphone && Audio.sourceMuted) {
            root.fail(Tr.tr("The microphone is muted"), "");
            return;
        }

        proc.command = ["songrec", "recognize", "--json", "--audio-device", root.microphone ? node.name : `${node.name}.monitor`];
        proc.timedOut = false;
        proc.cancelled = false;
        root.state = "listening";
        hideTimer.stop();
        root.call(3000);
        proc.running = true;
        patienceTimer.restart();
    }

    function somethingPlaying(): bool {
        return Music.playing || Players.list.some(p => p.isPlaying);
    }

    // Stops listening, or puts the result away
    function dismiss(): void {
        patienceTimer.stop();
        hideTimer.stop();
        callTimer.stop();
        root.state = "idle";
        if (proc.running) {
            proc.cancelled = true;
            proc.running = false;
        }
    }

    function call(length: int): void {
        callTimer.interval = length;
        callTimer.restart();
    }

    function fail(text: string, hint: string): void {
        root.errorText = text;
        root.errorHint = hint;
        root.finish("failed", 6000);
    }

    function finish(state: string, length: int): void {
        root.state = state;
        root.call(length);
        hideTimer.interval = length;
        hideTimer.restart();
    }

    function open(song: var): void {
        if (!song)
            return;
        const site = root.sites.find(s => s.id === SongIdSettings.values.site) ?? root.sites[0];
        const words = encodeURIComponent(`${song.artist} ${song.title}`.trim());
        // Shazam has a page for the song itself. Anywhere else has to be searched, as does a song without one
        Qt.openUrlExternally(site.search ? site.search + words : song.url || root.sites[0].search + words);
    }

    function copy(song: var): void {
        if (song)
            Quickshell.execDetached(["wl-copy", "--", root.label(song)]);
    }

    function label(song: var): string {
        return song?.artist ? `${song.artist} - ${song.title}` : song?.title ?? "";
    }

    function check(): void {
        checkProc.running = true;
    }

    function clearHistory(): void {
        root.history = [];
        historyFile.setText("[]");
    }

    function remember(song: var): void {
        if (!SongIdSettings.values.history)
            return;
        // One found again moves to the top
        const others = root.history.filter(s => s.title !== song.title || s.artist !== song.artist);
        root.history = [song, ...others].slice(0, root.historyLimit);
        historyFile.setText(JSON.stringify(root.history));
    }

    // SongRec prints Shazam's own answer
    function read(output: string): var {
        try {
            const track = JSON.parse(output).track;
            if (!track?.title)
                return null;
            const details = (track.sections ?? []).find(s => s.type === "SONG")?.metadata ?? [];
            const https = url => /^https:\/\//.test(url ?? "") ? url : "";
            return {
                title: track.title,
                artist: track.subtitle ?? "",
                album: details.find(d => d.title === "Album")?.text ?? "",
                art: https(track.images?.coverart),
                url: https(track.url),
                at: Date.now()
            };
        } catch (e) {
            return null;
        }
    }

    function ended(exitCode: int): void {
        patienceTimer.stop();
        if (proc.cancelled)
            return;

        const found = root.read(output.text);
        if (found) {
            root.song = found;
            root.remember(found);
            root.finish("found", 12000);
            return;
        }

        const errors = errorOutput.text;
        if (/rate-limited/i.test(errors))
            root.fail(Tr.tr("Shazam is busy"), Tr.tr("Try again in a few minutes"));
        else if (/network unreachable/i.test(errors))
            root.fail(Tr.tr("Could not reach Shazam"), "");
        else if (proc.timedOut)
            root.fail(Tr.tr("No song recognised"), "");
        else
            root.fail(Tr.tr("SongRec could not listen"), "");
        if (!proc.timedOut)
            console.warn("Song recognition: songrec exited with", exitCode, errors.trim().split("\n").pop());
    }

    Component.onCompleted: root.check()

    Process {
        id: proc

        property bool timedOut
        property bool cancelled
        property bool started

        // Its messages are looked through for what went wrong
        environment: ({
                LC_ALL: "C.UTF-8",
                LANGUAGE: "C"
            })
        stdout: StdioCollector {
            id: output
        }
        stderr: StdioCollector {
            id: errorOutput
        }
        onStarted: started = true
        onExited: exitCode => root.ended(exitCode)
        // A program that is not there never starts, so never exits either
        onRunningChanged: {
            if (running) {
                started = false;
            } else if (!started && root.listening) {
                patienceTimer.stop();
                root.installed = false;
                root.fail(Tr.tr("SongRec is not installed"), Tr.tr("Install the songrec package"));
            }
        }
    }

    Process {
        id: checkProc

        command: ["sh", "-c", "command -v songrec"]
        onExited: exitCode => {
            root.installed = exitCode === 0;
            root.checked = true;
        }
    }

    FileView {
        id: historyFile

        path: `${Paths.state}/songid.json`
        printErrors: false
        onLoaded: {
            try {
                const saved = JSON.parse(text());
                if (Array.isArray(saved))
                    root.history = saved.filter(s => s?.title).slice(0, root.historyLimit);
            } catch (e) {
                // Unreadable, so it starts again with the next song
            }
        }
    }

    Timer {
        id: patienceTimer

        interval: root.patience
        onTriggered: {
            proc.timedOut = true;
            proc.running = false;
        }
    }

    Timer {
        id: callTimer
    }

    Timer {
        id: hideTimer

        onTriggered: root.dismiss()
    }
}
