import QtQuick

// Nothing to run until it is asked to listen. It stops listening before the plugin goes
QtObject {
    function stop(): void {
        SongId.dismiss();
    }

    Component.onDestruction: SongId.dismiss()
}
