pragma Singleton

import Quickshell.Io
import qs.components.plugins

PluginSettings {
    property alias values: values

    plugin: "songid"

    JsonAdapter {
        id: values

        // What to listen to: "auto", "computer" or "microphone"
        property string source: "auto"
        // Where a song is opened, one of SongId.sites
        property string site: "youtube"
        // Whether the songs found are remembered, for the launcher
        property bool history: true
    }
}
