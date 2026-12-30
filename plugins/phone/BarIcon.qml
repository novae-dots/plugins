pragma ComponentBehavior: Bound

import QtQuick
import Caelestia.Config
import Caelestia.Scheme
import qs.components
import qs.components.controls
import qs.services

// Taskbar mark for paired phones. Shows transfer progress ring, pairing pulse, and low-battery
// warning; hovering opens Popout.qml and clicking opens Caelestia Connect (when installed) or
// refreshes devices.
StyledRect {
    id: root

    readonly property var device: KdeConnect.primary
    readonly property bool reachable: KdeConnect.isReachable(device)
    readonly property int charge: device?.batteryCharge ?? -1
    readonly property bool charging: device?.batteryCharging ?? false
    readonly property bool lowBattery: reachable && charge >= 0 && charge <= 15 && !charging
    readonly property bool transferring: KdeConnect.transfers.length > 0
    readonly property bool knownProgress: KdeConnect.transferProgress >= 0
    readonly property bool pairPending: KdeConnect.pairRequests.length > 0
    readonly property color accent: {
        if (lowBattery)
            return Colours.palette.error;
        if (pairPending || transferring || reachable)
            return Colours.palette.primary;
        return Colours.palette.onSurfaceVariant;
    }
    readonly property int size: Tokens.sizes.bar.innerWidth

    implicitWidth: root.size
    implicitHeight: root.size

    color: Colours.tPalette.surfaceContainer
    radius: Tokens.rounding.full

    CircularProgress {
        id: ring

        anchors.fill: parent
        anchors.margins: Tokens.padding.extraSmall / 2

        visible: root.transferring
        strokeWidth: 3
        value: root.knownProgress ? KdeConnect.transferProgress : 0.25
        fgColour: Colours.palette.primary
        bgColour: Qt.alpha(Colours.palette.outlineVariant, 0.6)

        RotationAnimator on rotation {
            running: root.transferring && root.visible && !root.knownProgress && PowerSaving.animations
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

        animate: true
        text: {
            if (root.pairPending)
                return "phonelink_ring";
            if (!root.device)
                return "phonelink";
            return root.reachable ? KdeConnect.deviceIcon(root.device) : "phonelink_off";
        }
        color: root.accent
        fill: (root.pairPending || root.reachable) ? 1 : 0
        fontStyle: Tokens.font.icon.small

        SequentialAnimation on opacity {
            running: root.pairPending && root.visible && PowerSaving.animations
            alwaysRunToEnd: true
            loops: Animation.Infinite

            Anim {
                from: 1
                to: 0.25
                duration: Tokens.anim.durations.large
                easing: Tokens.anim.standardAccel
            }
            Anim {
                from: 0.25
                to: 1
                duration: Tokens.anim.durations.large
                easing: Tokens.anim.standardDecel
            }
        }
    }

    StateLayer {
        radius: Tokens.rounding.full
        color: root.accent

        onClicked: {
            if (KdeConnect.usingCaelestiaConnect && KdeConnect.hasApp)
                KdeConnect.openApp([]);
            else
                KdeConnect.refresh();
        }
    }
}
