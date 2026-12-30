pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Caelestia
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Scheme
import qs.components
import qs.components.controls
import qs.utils

// Hover popout for the taskbar phone icon. Works with both KDE Connect and Caelestia Connect,
// exposing quick actions, pairing requests, active transfers, and (on Caelestia Connect) remote
// media controls and companion app shortcuts.
Item {
    id: root

    // The device whose screen mirroring was started from this popout, so errors can be toasted
    property string askedMirror

    implicitWidth: 340
    implicitHeight: layout.implicitHeight

    Component.onCompleted: {
        if (Scrcpy.available)
            Scrcpy.refresh();
    }

    Connections {
        function onFailed(device: string, error: string): void {
            if (device !== root.askedMirror)
                return;
            root.askedMirror = "";
            Toaster.toast(Tr.tr("Couldn't connect to the phone"), error, "error", Toast.Error);
        }

        function onPairingRequired(device: string): void {
            if (device !== root.askedMirror)
                return;
            root.askedMirror = "";
            Toaster.toast(Tr.tr("Couldn't connect to the phone"), Tr.tr("Start it from the phone card once, to pair wireless debugging"), "phonelink_lock", Toast.Warning);
        }

        function onSessionsChanged(): void {
            if (Scrcpy.isRunning(root.askedMirror))
                root.askedMirror = "";
        }

        target: Scrcpy
    }

    Connections {
        function onDeviceIdChanged(): void {
            if (SecondScreen.isRunning(root.askedMirror))
                root.askedMirror = "";
        }

        target: SecondScreen
    }

    ColumnLayout {
        id: layout

        anchors.left: parent.left
        anchors.right: parent.right
        spacing: Tokens.spacing.medium

        // Header
        RowLayout {
            Layout.topMargin: Tokens.padding.extraSmall
            Layout.fillWidth: true
            spacing: Tokens.spacing.small

            StyledText {
                Layout.fillWidth: true
                text: KdeConnect.usingCaelestiaConnect ? "Caelestia Connect" : "KDE Connect"
                font: Tokens.font.body.builders.medium.weight(Font.Medium).build()
            }

            IconButton {
                visible: KdeConnect.available
                type: IconButton.Text
                icon: "refresh"
                onClicked: KdeConnect.refresh()
            }
        }

        // Service not running state
        ColumnLayout {
            Layout.fillWidth: true
            visible: !KdeConnect.available
            spacing: Tokens.spacing.small

            StyledText {
                Layout.fillWidth: true
                text: Tr.tr("Service not running")
                color: Colours.palette.onSurfaceVariant
                font: Tokens.font.body.small
                wrapMode: Text.WordWrap
            }

            IconTextButton {
                Layout.fillWidth: true
                isRound: true
                inactiveColour: Colours.palette.primaryContainer
                inactiveOnColour: Colours.palette.onPrimaryContainer
                verticalPadding: Tokens.padding.extraSmall
                icon: "play_arrow"
                text: Tr.tr("Start service")
                onClicked: KdeConnect.startService()
            }
        }

        // Incoming pairing requests
        Repeater {
            model: ScriptModel {
                values: KdeConnect.pairRequests
            }

            StyledRect {
                id: request

                required property var modelData

                Layout.fillWidth: true
                implicitHeight: reqLayout.implicitHeight + Tokens.padding.medium * 2
                radius: Tokens.rounding.large
                color: Colours.palette.primaryContainer

                ColumnLayout {
                    id: reqLayout

                    anchors.fill: parent
                    anchors.margins: Tokens.padding.medium
                    spacing: Tokens.spacing.small

                    RowLayout {
                        spacing: Tokens.spacing.small

                        MaterialIcon {
                            text: "phonelink_ring"
                            color: Colours.palette.onPrimaryContainer
                            fill: 1
                        }

                        StyledText {
                            Layout.fillWidth: true
                            text: `${Tr.tr("Pairing request")}: ${request.modelData.name}`
                            color: Colours.palette.onPrimaryContainer
                            elide: Text.ElideRight
                        }
                    }

                    StyledText {
                        visible: (request.modelData.verificationKey ?? "") !== ""
                        text: Tr.tr("Key: %1").arg(request.modelData.verificationKey ?? "")
                        color: Colours.palette.onPrimaryContainer
                        font: Tokens.font.mono.medium
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Tokens.spacing.small

                        IconTextButton {
                            Layout.fillWidth: true
                            type: IconTextButton.Tonal
                            isRound: true
                            verticalPadding: Tokens.padding.extraSmall
                            icon: "close"
                            text: Tr.tr("Reject")
                            onClicked: KdeConnect.cancelPairing(request.modelData.id)
                        }

                        IconTextButton {
                            Layout.fillWidth: true
                            isRound: true
                            verticalPadding: Tokens.padding.extraSmall
                            icon: "check"
                            text: Tr.tr("Accept")
                            onClicked: KdeConnect.acceptPairing(request.modelData.id)
                        }
                    }
                }
            }
        }

        // Empty state
        StyledText {
            Layout.fillWidth: true
            visible: KdeConnect.available && KdeConnect.allPaired.length === 0 && KdeConnect.pairRequests.length === 0
            text: `${Tr.tr("No paired devices")} · ${Tr.tr("Open KDE Connect on your phone")}`
            color: Colours.palette.onSurfaceVariant
            font: Tokens.font.body.small
            wrapMode: Text.WordWrap
        }

        // Paired devices
        Repeater {
            model: ScriptModel {
                values: KdeConnect.allPaired
            }

            ColumnLayout {
                id: dev

                required property var modelData
                readonly property var st: modelData.state ?? {}
                readonly property int charge: modelData.batteryCharge ?? -1
                readonly property bool charging: modelData.batteryCharging ?? false
                readonly property bool reachable: KdeConnect.isReachable(modelData)
                readonly property bool mounted: KdeConnect.isMounted(modelData.id)
                readonly property bool mountBusy: KdeConnect.isMountBusy(modelData.id)
                readonly property var player: {
                    const m = st.mprisremote;
                    if (!m || !m.players?.length)
                        return null;
                    return m.players.find(p => p.name === m.current) ?? m.players[0];
                }

                Layout.fillWidth: true
                spacing: Tokens.spacing.small
                opacity: dev.reachable ? 1 : 0.6

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Tokens.spacing.medium

                    StyledRect {
                        implicitWidth: implicitHeight
                        implicitHeight: devIcon.implicitHeight + Tokens.padding.small * 2
                        radius: Tokens.rounding.full
                        color: dev.reachable ? Colours.palette.primary : Colours.palette.surfaceContainerHighest

                        MaterialIcon {
                            id: devIcon

                            anchors.centerIn: parent
                            text: KdeConnect.deviceIcon(dev.modelData)
                            color: dev.reachable ? Colours.palette.onPrimary : Colours.palette.onSurfaceVariant
                            fontStyle: Tokens.font.icon.medium
                            fill: 1
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 0

                        StyledText {
                            Layout.fillWidth: true
                            text: dev.modelData.name
                            elide: Text.ElideRight
                            font: Tokens.font.body.builders.medium.weight(Font.Medium).build()
                        }

                        StyledText {
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                            color: Colours.palette.onSurfaceVariant
                            font: Tokens.font.body.small
                            text: {
                                if (!dev.reachable)
                                    return Tr.tr("Disconnected");
                                const parts = [Tr.tr("Connected")];
                                const net = PhoneSignal.label(dev.modelData.id);
                                if (net)
                                    parts.push(net);
                                const unread = dev.st.sms?.unread ?? 0;
                                if (unread > 0)
                                    parts.push(Tr.tr("%1 unread").arg(unread));
                                return parts.join(" · ");
                            }
                        }
                    }

                    MaterialIcon {
                        visible: dev.reachable && PhoneSignal.signals[dev.modelData.id] !== undefined
                        text: PhoneSignal.icon(dev.modelData.id)
                        color: Colours.palette.onSurfaceVariant
                    }

                    MaterialIcon {
                        visible: dev.reachable && dev.charge >= 0
                        text: Icons.getBatteryIcon(dev.charge / 100, dev.charging)
                        color: dev.charge <= 15 && !dev.charging ? Colours.palette.error : Colours.palette.onSurfaceVariant
                        fill: 1
                    }

                    StyledText {
                        visible: dev.reachable && dev.charge >= 0
                        text: `${dev.charge}%`
                        color: Colours.palette.onSurfaceVariant
                        font: Tokens.font.body.small
                    }
                }

                // Quick actions
                RowLayout {
                    Layout.fillWidth: true
                    visible: dev.reachable
                    spacing: Tokens.spacing.small

                    IconButton {
                        readonly property bool on: SecondScreen.isRunning(dev.modelData.id)

                        visible: on || (SecondScreen.available && SecondScreen.deviceId === "")
                        type: on ? IconButton.Filled : IconButton.Tonal
                        isRound: true
                        disabled: Scrcpy.isBusy(dev.modelData.id)
                        icon: on ? "desktop_access_disabled" : "add_to_queue"
                        onClicked: {
                            if (on) {
                                SecondScreen.stop();
                            } else {
                                root.askedMirror = dev.modelData.id;
                                SecondScreen.start(dev.modelData.id);
                            }
                        }
                    }

                    IconButton {
                        readonly property bool on: Scrcpy.isRunning(dev.modelData.id) && !Scrcpy.isDesktop(dev.modelData.id)

                        visible: Scrcpy.available
                        type: on ? IconButton.Filled : IconButton.Tonal
                        isRound: true
                        disabled: Scrcpy.isBusy(dev.modelData.id) || Scrcpy.isDesktop(dev.modelData.id)
                        icon: on ? "stop_screen_share" : "screen_share"
                        onClicked: {
                            if (on) {
                                Scrcpy.stop(dev.modelData.id);
                            } else {
                                root.askedMirror = dev.modelData.id;
                                Scrcpy.start(dev.modelData.id);
                            }
                        }
                    }

                    IconButton {
                        readonly property bool on: Scrcpy.isDesktop(dev.modelData.id)

                        visible: Scrcpy.available
                        type: on ? IconButton.Filled : IconButton.Tonal
                        isRound: true
                        disabled: Scrcpy.isBusy(dev.modelData.id) || (Scrcpy.isRunning(dev.modelData.id) && !on)
                        icon: on ? "stop_screen_share" : "desktop_windows"
                        onClicked: {
                            if (on) {
                                Scrcpy.stop(dev.modelData.id);
                            } else {
                                root.askedMirror = dev.modelData.id;
                                Scrcpy.start(dev.modelData.id, true);
                            }
                        }
                    }

                    IconButton {
                        visible: !KdeConnect.usingCaelestiaConnect || KdeConnect.ccLoaded(dev.modelData, "sftp")
                        type: dev.mounted ? IconButton.Filled : IconButton.Tonal
                        isRound: true
                        disabled: dev.mountBusy
                        icon: dev.mountBusy ? "hourglass_top" : "folder_open"
                        onClicked: KdeConnect.browse(dev.modelData.id)
                    }

                    IconButton {
                        visible: !KdeConnect.usingCaelestiaConnect || KdeConnect.ccLoaded(dev.modelData, "share")
                        type: IconButton.Tonal
                        isRound: true
                        icon: "upload_file"
                        onClicked: KdeConnect.pickAndShare(dev.modelData.id)
                    }

                    IconButton {
                        visible: !KdeConnect.usingCaelestiaConnect || KdeConnect.ccLoaded(dev.modelData, "clipboard")
                        type: IconButton.Tonal
                        isRound: true
                        icon: "content_paste_go"
                        onClicked: {
                            KdeConnect.sendClipboard(dev.modelData.id, null);
                            Toaster.toast(Tr.tr("Clipboard sent"), dev.modelData.name, "content_paste_go", Toast.Info);
                        }
                    }

                    IconButton {
                        visible: KdeConnect.usingCaelestiaConnect && KdeConnect.hasApp && KdeConnect.ccLoaded(dev.modelData, "sms")
                        type: IconButton.Tonal
                        isRound: true
                        icon: "sms"
                        onClicked: KdeConnect.openApp(["--device", dev.modelData.id, "--page", "messages"])
                    }
                }

                // Remote media card (when playing on phone via Caelestia Connect)
                StyledRect {
                    Layout.fillWidth: true
                    visible: dev.reachable && dev.player !== null
                    implicitHeight: mediaRow.implicitHeight + Tokens.padding.small * 2
                    radius: Tokens.rounding.large
                    color: Colours.tPalette.surfaceContainerHigh

                    RowLayout {
                        id: mediaRow

                        anchors.fill: parent
                        anchors.margins: Tokens.padding.small
                        spacing: Tokens.spacing.small

                        ClipRect {
                            implicitWidth: 36
                            implicitHeight: 36
                            radius: Tokens.rounding.small
                            color: Colours.palette.surfaceContainerHighest

                            Image {
                                anchors.fill: parent
                                visible: (dev.player?.art ?? "") !== ""
                                source: dev.player?.art ? `file://${dev.player.art}` : ""
                                fillMode: Image.PreserveAspectCrop
                                asynchronous: true
                                sourceSize.width: 72
                                sourceSize.height: 72
                            }

                            MaterialIcon {
                                anchors.centerIn: parent
                                visible: !(dev.player?.art)
                                text: "music_note"
                                color: Colours.palette.onSurfaceVariant
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 0

                            StyledText {
                                Layout.fillWidth: true
                                text: dev.player?.title || dev.player?.name || ""
                                elide: Text.ElideRight
                            }

                            StyledText {
                                Layout.fillWidth: true
                                text: dev.player?.artist || dev.player?.name || ""
                                elide: Text.ElideRight
                                color: Colours.palette.onSurfaceVariant
                                font: Tokens.font.body.small
                            }
                        }

                        IconButton {
                            type: IconButton.Text
                            icon: "skip_previous"
                            onClicked: KdeConnect.media(dev.modelData.id, "Previous")
                        }
                        IconButton {
                            type: IconButton.Text
                            icon: dev.player?.playing ? "pause" : "play_arrow"
                            onClicked: KdeConnect.media(dev.modelData.id, "PlayPause")
                        }
                        IconButton {
                            type: IconButton.Text
                            icon: "skip_next"
                            onClicked: KdeConnect.media(dev.modelData.id, "Next")
                        }
                    }
                }

                StyledText {
                    readonly property int count: dev.st.notifications?.items?.length ?? 0

                    visible: dev.reachable && count > 0
                    text: count === 1 ? Tr.tr("1 notification") : Tr.tr("%1 notifications").arg(count)
                    color: Colours.palette.onSurfaceVariant
                    font: Tokens.font.body.small
                }
            }
        }

        // Active transfers
        Repeater {
            model: ScriptModel {
                values: KdeConnect.transfers
            }

            ColumnLayout {
                id: transfer

                required property var modelData

                Layout.fillWidth: true
                spacing: Tokens.spacing.extraSmall

                StyledText {
                    Layout.fillWidth: true
                    text: Tr.tr(transfer.modelData.direction === "upload" ? "Sending %1" : "Receiving %1").arg(transfer.modelData.filename)
                    elide: Text.ElideMiddle
                    font: Tokens.font.body.small
                }

                StyledRect {
                    Layout.fillWidth: true
                    implicitHeight: 4
                    radius: Tokens.rounding.full
                    color: Colours.palette.surfaceContainerHighest

                    StyledRect {
                        width: parent.width * (transfer.modelData.total > 0 ? transfer.modelData.bytes / transfer.modelData.total : 0)
                        height: parent.height
                        radius: Tokens.rounding.full
                        color: Colours.palette.primary
                    }
                }
            }
        }

        // Nearby unpaired devices
        StyledText {
            visible: KdeConnect.unpairedDevices.filter(d => d.pairState !== KdeConnect.pairRequestedByPeer).length > 0
            text: Tr.tr("Available devices")
            color: Colours.palette.onSurfaceVariant
            font: Tokens.font.body.small
        }

        Repeater {
            model: ScriptModel {
                values: KdeConnect.unpairedDevices.filter(d => d.pairState !== KdeConnect.pairRequestedByPeer)
            }

            RowLayout {
                id: avail

                required property var modelData
                readonly property bool requested: avail.modelData.pairState === KdeConnect.pairRequested

                Layout.fillWidth: true
                spacing: Tokens.spacing.small

                MaterialIcon {
                    text: KdeConnect.deviceIcon(avail.modelData)
                }

                StyledText {
                    Layout.fillWidth: true
                    text: avail.modelData.name
                    elide: Text.ElideRight
                }

                IconTextButton {
                    type: IconTextButton.Tonal
                    isRound: true
                    verticalPadding: Tokens.padding.extraSmall
                    icon: avail.requested ? "hourglass_top" : "link"
                    text: avail.requested ? (avail.modelData.verificationKey || Tr.tr("Pending")) : Tr.tr("Pair")
                    onClicked: avail.requested ? KdeConnect.cancelPairing(avail.modelData.id) : KdeConnect.requestPairing(avail.modelData.id)
                }
            }
        }

        // Open standalone Caelestia Connect app
        IconTextButton {
            Layout.fillWidth: true
            visible: KdeConnect.usingCaelestiaConnect && KdeConnect.hasApp
            isRound: true
            inactiveColour: Colours.palette.primaryContainer
            inactiveOnColour: Colours.palette.onPrimaryContainer
            verticalPadding: Tokens.padding.extraSmall
            text: Tr.tr("Open app")
            icon: "phonelink_setup"
            onClicked: KdeConnect.openApp([])
        }
    }
}
