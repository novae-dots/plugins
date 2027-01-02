import QtQuick
import Quickshell.Widgets
import Caelestia.Config
import Caelestia.Scheme
import qs.components
import qs.components.controls
import qs.services

// What the bubble and the taskbar both show: a turning ring while it listens, then the song's cover
Item {
    id: root

    property real ringMargin: Tokens.padding.extraSmall
    readonly property bool failed: SongId.state === "failed"

    CircularProgress {
        id: ring

        anchors.fill: parent
        anchors.margins: root.ringMargin
        visible: SongId.listening
        strokeWidth: 3
        value: 0.25
        fgColour: Colours.palette.primary
        bgColour: Qt.alpha(Colours.palette.outlineVariant, 0.6)

        RotationAnimator on rotation {
            // Only while it is seen: a running animator redraws the window every frame
            running: ring.visible && PowerSaving.animations
            loops: Animation.Infinite
            from: 0
            to: 360
            duration: 1400
        }
    }

    MaterialIcon {
        anchors.centerIn: parent
        visible: cover.status !== Image.Ready
        text: root.failed ? "music_off" : !SongId.listening ? "music_note" : SongId.microphone ? "mic" : "speaker"
        color: root.failed ? Colours.palette.error : Colours.palette.primary
        fill: SongId.listening ? 0 : 1
        fontStyle: Tokens.font.icon.small
    }

    ClippingRectangle {
        anchors.fill: parent
        anchors.margins: root.ringMargin
        visible: cover.status === Image.Ready
        radius: Tokens.rounding.full
        color: "transparent"

        Image {
            id: cover

            anchors.fill: parent
            source: SongId.state === "found" ? SongId.song?.art ?? "" : ""
            asynchronous: true
            fillMode: Image.PreserveAspectCrop
            sourceSize.width: 128
            sourceSize.height: 128
        }
    }
}
