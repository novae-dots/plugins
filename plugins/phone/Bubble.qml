pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Scheme
import qs.components
import qs.components.controls
import qs.services

// Notch bubble for paired phones: shows connection/battery status on an empty workspace, live
// file transfer progress, or an urgent incoming pairing request with Accept / Reject controls.
Item {
    id: root

    property real expandProg
    property bool mirrored

    // With room after it, as the text would otherwise run into the notch's rounded edge
    readonly property real detailWidth: detail.implicitWidth + Tokens.padding.medium

    readonly property var request: KdeConnect.pairRequests[0] ?? null
    readonly property var transfer: KdeConnect.transfers[0] ?? null
    readonly property var device: KdeConnect.primary
    readonly property bool reachable: KdeConnect.isReachable(device)
    readonly property int charge: device?.batteryCharge ?? -1
    readonly property bool charging: device?.batteryCharging ?? false
    readonly property bool lowBattery: reachable && charge >= 0 && charge <= 15 && !charging
    readonly property bool transferring: root.transfer !== null
    readonly property bool knownProgress: KdeConnect.transferProgress >= 0

    readonly property color accent: {
        if (root.lowBattery)
            return Colours.palette.error;
        if (root.request || root.transferring || root.reachable)
            return Colours.palette.primary;
        return Colours.palette.onSurfaceVariant;
    }

    readonly property int nameWidth: 220
    readonly property real textProg: Math.max(0, Math.min(1, (root.expandProg - 0.4) / 0.6))

    readonly property string headline: {
        if (root.request)
            return `${Tr.tr("Pairing request")}: ${root.request.name}`;
        if (root.transfer)
            return Tr.tr(root.transfer.direction === "upload" ? "Sending %1" : "Receiving %1").arg(root.transfer.filename);
        if (root.device)
            return root.device.name;
        return Tr.tr("Phone");
    }

    readonly property string subtitle: {
        if (root.request)
            return root.request.verificationKey ? Tr.tr("Key: %1").arg(root.request.verificationKey) : Tr.tr("Accept or reject pairing");
        if (root.transfer)
            return root.knownProgress ? `${Math.round(KdeConnect.transferProgress * 100)}%` : Tr.tr("Transferring…");
        if (!KdeConnect.available)
            return Tr.tr("Service not running");
        if (!root.device)
            return Tr.tr("No paired devices");
        if (!root.reachable)
            return Tr.tr("Disconnected");

        const parts = [Tr.tr("Connected")];
        if (root.charge >= 0)
            parts.push(root.charging ? `${root.charge}% ⚡` : `${root.charge}%`);
        const network = PhoneSignal.label(root.device.id);
        if (network)
            parts.push(network);
        const unread = root.device.state?.sms?.unread ?? 0;
        if (unread > 0)
            parts.push(Tr.tr("%1 unread").arg(unread));
        return parts.join(" · ");
    }

    Item {
        id: circle

        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.left: root.mirrored ? undefined : parent.left
        anchors.right: root.mirrored ? parent.right : undefined

        implicitWidth: height

        CircularProgress {
            id: ring

            anchors.fill: parent
            anchors.margins: Tokens.padding.extraSmall

            visible: root.transferring
            strokeWidth: Math.max(3, Math.round(width / 12))
            value: root.knownProgress ? KdeConnect.transferProgress : 0.25
            fgColour: Colours.palette.primary
            bgColour: Qt.alpha(Colours.palette.outlineVariant, 0.6)

            RotationAnimator on rotation {
                running: root.transferring && !root.knownProgress && PowerSaving.animations
                loops: Animation.Infinite
                from: 0
                to: 360
                duration: 1400
            }

            Binding {
                target: ring
                property: "rotation"
                value: 0
                when: root.knownProgress || !PowerSaving.animations
            }
        }

        MaterialIcon {
            anchors.centerIn: parent

            text: {
                if (root.request)
                    return "phonelink_ring";
                if (!root.device)
                    return "phonelink";
                return root.reachable ? KdeConnect.deviceIcon(root.device) : "phonelink_off";
            }
            color: root.accent
            fill: (root.request || root.reachable) ? 1 : 0
            fontStyle: Tokens.font.icon.small
        }

        TapHandler {
            onTapped: {
                if (KdeConnect.usingCaelestiaConnect && KdeConnect.hasApp)
                    KdeConnect.openApp([]);
                else
                    KdeConnect.refresh();
            }
        }
    }

    Item {
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.left: root.mirrored ? parent.left : circle.right
        anchors.right: root.mirrored ? circle.left : parent.right

        visible: root.expandProg > 0.001
        clip: true

        RowLayout {
            id: detail

            LayoutMirroring.enabled: root.mirrored
            LayoutMirroring.childrenInherit: true

            anchors.verticalCenter: parent.verticalCenter
            anchors.left: root.mirrored ? undefined : parent.left
            anchors.right: root.mirrored ? parent.right : undefined
            anchors.leftMargin: root.mirrored ? 0 : Tokens.spacing.small
            anchors.rightMargin: root.mirrored ? Tokens.spacing.small : 0

            opacity: root.textProg
            spacing: Tokens.spacing.small

            ColumnLayout {
                Layout.alignment: Qt.AlignVCenter
                spacing: 0

                StyledText {
                    Layout.maximumWidth: root.nameWidth
                    text: root.headline
                    color: Colours.palette.onSurface
                    font: Tokens.font.label.large
                    elide: Text.ElideRight
                }

                StyledText {
                    Layout.maximumWidth: root.nameWidth
                    text: root.subtitle
                    color: root.lowBattery ? Colours.palette.error : Colours.palette.onSurfaceVariant
                    font: Tokens.font.label.small
                    elide: Text.ElideRight
                }
            }

            IconButton {
                Layout.alignment: Qt.AlignVCenter
                visible: root.request !== null
                icon: "check"
                type: IconButton.Text
                padding: Tokens.padding.extraSmall / 2
                font: Tokens.font.icon.small
                onClicked: if (root.request)
                    KdeConnect.acceptPairing(root.request.id)
            }

            IconButton {
                Layout.alignment: Qt.AlignVCenter
                Layout.rightMargin: Tokens.spacing.extraSmall
                visible: root.request !== null
                icon: "close"
                type: IconButton.Text
                padding: Tokens.padding.extraSmall / 2
                font: Tokens.font.icon.small
                onClicked: if (root.request)
                    KdeConnect.cancelPairing(root.request.id)
            }

            IconButton {
                Layout.alignment: Qt.AlignVCenter
                Layout.rightMargin: Tokens.spacing.extraSmall
                visible: root.request === null && KdeConnect.usingCaelestiaConnect && KdeConnect.hasApp
                icon: "open_in_new"
                type: IconButton.Text
                padding: Tokens.padding.extraSmall / 2
                font: Tokens.font.icon.small
                onClicked: KdeConnect.openApp([])
            }
        }
    }
}
