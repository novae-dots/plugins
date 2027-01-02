pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Scheme
import qs.components.controls
import qs.modules.nexus.common

ColumnLayout {
    id: root

    readonly property list<MenuItem> sourceItems: [
        MenuItem {
            value: "auto"
            text: Tr.tr("Automatic")
            icon: "auto_awesome"
        },
        MenuItem {
            value: "computer"
            text: Tr.tr("This computer")
            icon: "speaker"
        },
        MenuItem {
            value: "microphone"
            text: Tr.tr("Microphone")
            icon: "mic"
        }
    ]
    readonly property list<MenuItem> siteItems: [
        MenuItem {
            value: "youtube"
            text: "YouTube"
            icon: "smart_display"
        },
        MenuItem {
            value: "ytmusic"
            text: "YouTube Music"
            icon: "play_circle"
        },
        MenuItem {
            value: "spotify"
            text: "Spotify"
            icon: "graphic_eq"
        },
        MenuItem {
            value: "shazam"
            text: "Shazam"
            icon: "music_cast"
        }
    ]

    spacing: Tokens.spacing.extraSmall / 2

    Component.onCompleted: SongId.check()

    SectionHeader {
        text: Tr.tr("Status")
    }

    PluginStatus {
        first: true
        last: true
        icon: SongId.installed || !SongId.checked ? "check_circle" : "error"
        colour: SongId.installed || !SongId.checked ? Colours.palette.tertiary : Colours.palette.error
        headline: SongId.installed || !SongId.checked ? Tr.tr("Ready") : Tr.tr("SongRec is not installed")
        text: SongId.installed || !SongId.checked ? Tr.tr("Shazam gets a fingerprint of the sound, not the recording, and only when you start it") : Tr.tr("Install the songrec package, which does the listening")
    }

    SectionHeader {
        text: Tr.tr("Settings")
    }

    SelectRow {
        first: true
        label: Tr.tr("Listen to")
        subtext: Tr.tr("Automatic uses the microphone when nothing is playing")
        menuItems: root.sourceItems
        active: root.sourceItems.find(i => i.value === SongIdSettings.values.source) ?? root.sourceItems[0]
        onSelected: item => SongIdSettings.values.source = item.value
    }

    SelectRow {
        label: Tr.tr("Open songs in")
        menuItems: root.siteItems
        active: root.siteItems.find(i => i.value === SongIdSettings.values.site) ?? root.siteItems[0]
        onSelected: item => SongIdSettings.values.site = item.value
    }

    ToggleRow {
        text: Tr.tr("Remember songs")
        subtext: Tr.tr("Keep the last %1 under Previous songs in >song").arg(SongId.historyLimit)
        checked: SongIdSettings.values.history
        onToggled: SongIdSettings.values.history = checked
    }

    RowButton {
        last: true
        icon: "delete"
        text: Tr.tr("Forget the songs found")
        disabled: SongId.history.length === 0
        onClicked: SongId.clearHistory()
    }
}
