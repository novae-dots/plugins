import QtQuick
import Caelestia.Config
import Caelestia.Scheme
import qs.components

// The bubble, drawn in the taskbar. Clicking it opens the song, or puts it away without one
StyledRect {
    implicitWidth: Tokens.sizes.bar.innerWidth
    implicitHeight: Tokens.sizes.bar.innerWidth
    color: Colours.tPalette.surfaceContainer
    radius: Tokens.rounding.full

    SongIcon {
        anchors.fill: parent
        ringMargin: Tokens.padding.extraSmall / 2
    }

    StateLayer {
        radius: Tokens.rounding.full
        onClicked: {
            if (SongId.state === "found")
                SongId.open(SongId.song);
            else
                SongId.dismiss();
        }
    }
}
