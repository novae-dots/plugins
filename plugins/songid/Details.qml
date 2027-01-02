import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Scheme
import qs.components
import qs.components.controls

// Opens when the taskbar's icon is hovered, with what the bubble says
ColumnLayout {
    id: root

    readonly property bool found: SongId.state === "found"
    readonly property int nameWidth: 240

    spacing: Tokens.spacing.small

    StyledText {
        Layout.maximumWidth: root.nameWidth
        text: SongId.headline
        color: Colours.palette.onSurface
        font: Tokens.font.label.large
        elide: Text.ElideRight
    }

    StyledText {
        Layout.maximumWidth: root.nameWidth
        visible: text !== ""
        text: SongId.detail
        color: Colours.palette.onSurfaceVariant
        font: Tokens.font.label.small
        elide: Text.ElideRight
    }

    RowLayout {
        Layout.topMargin: Tokens.spacing.extraSmall
        spacing: Tokens.spacing.small

        TextButton {
            visible: root.found
            text: Tr.tr("Open")
            type: TextButton.Tonal
            onClicked: SongId.open(SongId.song)
        }

        TextButton {
            visible: root.found
            text: Tr.tr("Copy")
            type: TextButton.Tonal
            onClicked: SongId.copy(SongId.song)
        }

        TextButton {
            text: SongId.listening ? Tr.tr("Stop") : Tr.tr("Dismiss")
            type: TextButton.Text
            onClicked: SongId.dismiss()
        }
    }
}
