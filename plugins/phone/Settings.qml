import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import qs.components.controls
import qs.modules.nexus.common

ColumnLayout {
    id: root

    MenuItem {
        id: autoBackendItem

        readonly property string value: "auto"

        text: Tr.tr("Automatic")
        icon: "auto_awesome"
    }

    Component {
        id: backendItemComp

        MenuItem {
            property string value
        }
    }

    readonly property list<MenuItem> backends: {
        const items = [autoBackendItem];
        for (const b of KdeConnect.backends) {
            items.push(backendItemComp.createObject(root, {
                value: b.backendId,
                text: b.name,
                icon: b.icon
            }));
        }
        return items;
    }

    readonly property list<MenuItem> sides: [
        MenuItem {
            readonly property string value: "right"

            text: Tr.tr("Right")
            icon: "arrow_forward"
        },
        MenuItem {
            readonly property string value: "left"

            text: Tr.tr("Left")
            icon: "arrow_back"
        },
        MenuItem {
            readonly property string value: "above"

            text: Tr.tr("Above")
            icon: "arrow_upward"
        },
        MenuItem {
            readonly property string value: "below"

            text: Tr.tr("Below")
            icon: "arrow_downward"
        }
    ]

    spacing: Tokens.spacing.extraSmall / 2

    SectionHeader {
        text: Tr.tr("Phone share")
    }

    SelectRow {
        first: true
        label: Tr.tr("Backend")
        subtext: {
            if (!KdeConnect.available)
                return KdeConnect.active.failed ? Tr.tr("Using %1 (failed to start)").arg(KdeConnect.backendName) : Tr.tr("Using %1 (not running)").arg(KdeConnect.backendName);
            return Tr.tr("Using %1").arg(KdeConnect.backendName);
        }

        Component.onCompleted: {
            const row = children.find(c => c.layoutDirection !== undefined);
            if (!row)
                return;
            const menuButton = row.children[row.children.length - 1];
            retryButton.parent = row;
            retryButton.stackBefore(menuButton);
        }

        IconButton {
            id: retryButton

            visible: KdeConnect.anyFailed
            type: IconButton.Tonal
            icon: "refresh"
            onClicked: KdeConnect.retry()
        }
        menuItems: root.backends
        active: root.backends.find(b => b.value === PhoneSettings.values.backend) ?? root.backends[0]
        onSelected: item => PhoneSettings.values.backend = item.value
    }

    ToggleRow {
        text: Tr.tr("Show taskbar icon")
        subtext: Tr.tr("Phone status and quick actions in the taskbar while a phone is connected")
        checked: PhoneSettings.values.showBarIcon
        onToggled: PhoneSettings.values.showBarIcon = checked
    }

    ToggleRow {
        text: Tr.tr("Show notch bubble")
        subtext: Tr.tr("Phone status beside the notch while a phone is connected, and pairing requests as they come in")
        checked: PhoneSettings.values.showNotchBubble
        onToggled: PhoneSettings.values.showNotchBubble = checked
    }

    ToggleRow {
        text: Tr.tr("Hide when no phone is connected")
        subtext: Tr.tr("Only show the phone card while a phone is in reach, including one waiting to be paired")
        checked: PhoneSettings.values.autoHide
        onToggled: PhoneSettings.values.autoHide = checked
    }

    ToggleRow {
        last: true
        text: Tr.tr("Commands on the phone")
        subtext: Tr.tr("Lock, do not disturb, game mode, wallpaper and screenshot, under Run command in the KDE Connect app")
        checked: PhoneSettings.values.quickCommands
        onToggled: PhoneSettings.values.quickCommands = checked
    }

    SectionHeader {
        text: Tr.tr("Second display")
    }

    ToggleRow {
        first: true
        last: !PhoneSettings.values.secondScreen
        enabled: SecondScreen.supported
        text: Tr.tr("Use a phone as a display")
        subtext: {
            if (!SecondScreen.supported)
                return Tr.tr("Only works on Hyprland");
            if (PhoneSettings.values.secondScreen && !SecondScreen.installed)
                return Tr.tr("Install wayvnc to use this");
            if (PhoneSettings.values.secondScreen && !Scrcpy.available)
                return Tr.tr("Install adb and scrcpy to use this");
            return Tr.tr("Adds it to the phone card's menu. Needs wayvnc here, USB or wireless debugging and a VNC app such as AVNC on the phone");
        }
        checked: PhoneSettings.values.secondScreen
        onToggled: PhoneSettings.values.secondScreen = checked
    }

    SelectRow {
        last: true
        visible: PhoneSettings.values.secondScreen
        label: Tr.tr("Position")
        subtext: Tr.tr("Which side of the other displays it goes on")
        menuItems: root.sides
        active: root.sides.find(s => s.value === PhoneSettings.values.secondScreenSide) ?? root.sides[0]
        onSelected: item => PhoneSettings.values.secondScreenSide = item.value
    }
}
