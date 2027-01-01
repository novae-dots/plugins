import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia.I18n

// Typing the launcher's action prefix and gpu lists the graphics modes an ASUS laptop has, and picking one
// has asusctl switch to it. Two firmware settings make up a mode, and both wait for a restart
Scope {
    id: root

    readonly property string command: "gpu"
    readonly property string name: Tr.tr("GPU mode")
    readonly property string icon: "developer_board"
    readonly property string description: Tr.tr("Switch the graphics mode with asusctl")

    // What each setting is now and what it will be after a restart, or null where the laptop does not have it
    property var dgpuDisable: null
    property var gpuMux: null
    property bool probed: false
    // Since 7.3.6 Linux refuses to turn the dedicated GPU off while the firmware says it is powered, but many
    // laptops give its temperature there instead of 0 or 1, and are refused whatever it is doing
    property bool offRefused: false
    // Keeps the mode picked until after the restart, to tell whether it was applied
    readonly property string askedFile: `${Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state"}/caelestia/asus-gpu-mode`
    // Which mode was picked last, for the notification
    property var requested: null

    // The firmware refuses to turn the dedicated GPU off while it drives the screen, or to give it the screen
    // while it is off, so each mode lists its settings in the order that is always allowed
    readonly property var allModes: [
        {
            id: "integrated",
            name: Tr.tr("Integrated"),
            desc: Tr.tr("Dedicated graphics off, for the longest battery life"),
            icon: "battery_saver",
            settings: [["gpu_mux_mode", 1], ["dgpu_disable", 1]]
        },
        {
            id: "hybrid",
            name: Tr.tr("Hybrid"),
            desc: Tr.tr("Dedicated graphics only for the apps that ask for it"),
            icon: "developer_board",
            settings: [["dgpu_disable", 0], ["gpu_mux_mode", 1]]
        },
        {
            id: "ultimate",
            name: Tr.tr("Ultimate"),
            desc: Tr.tr("Dedicated graphics drives the screen, for the best performance"),
            icon: "speed",
            settings: [["dgpu_disable", 0], ["gpu_mux_mode", 0]]
        }
    ]
    readonly property var modes: allModes.filter(mode => {
        if (mode.id === "integrated")
            return dgpuDisable !== null;
        if (mode.id === "ultimate")
            return gpuMux !== null;
        return dgpuDisable !== null || gpuMux !== null;
    })
    readonly property string currentMode: modeFor(dgpuDisable?.current ?? 0, gpuMux?.current ?? 1)
    readonly property string nextMode: modeFor(dgpuDisable?.next ?? 0, gpuMux?.next ?? 1)

    function modeFor(disabled: int, mux: int): string {
        return mux === 0 ? "ultimate" : disabled === 1 ? "integrated" : "hybrid";
    }

    // The launcher has just switched to this command
    function opened(): void {
        readSettings.running = true;
    }

    // Every mode, whatever is typed after the command: there are only ever a handful
    function results(search: string): var {
        if (!probed)
            return [];
        if (modes.length === 0)
            return [
                {
                    name: Tr.tr("No graphics modes to switch"),
                    desc: Tr.tr("This needs an ASUS laptop with asusctl installed and asusd running"),
                    icon: "error",
                    onClicked: list => list.screenState.launcher = false
                }
            ];

        return modes.map(mode => ({
                    name: mode.name,
                    desc: describe(mode),
                    icon: mode.icon,
                    onClicked: list => {
                        list.screenState.launcher = false;
                        root.switchTo(mode);
                    }
                }));
    }

    function describe(mode: var): string {
        if (mode.id === currentMode)
            return Tr.tr("In use now");
        if (mode.id === "integrated" && offRefused)
            return Tr.tr("This version of Linux is likely to refuse it on this laptop");
        return mode.id === nextMode ? Tr.tr("Starts after a restart") : mode.desc;
    }

    function switchTo(mode: var): void {
        if (setMode.running || (mode.id === currentMode && mode.id === nextMode))
            return;

        requested = mode;
        const has = {
            dgpu_disable: dgpuDisable,
            gpu_mux_mode: gpuMux
        };
        const settings = mode.settings.filter(([name]) => has[name] !== null);
        // What they are now goes along too, to go back to if only one of them is accepted
        setMode.command = ["sh", "-c", setMode.script, "sh", mode.id === currentMode ? "" : mode.id, ...settings.reduce((args, [name, value]) => args.concat(name, String(value), String(has[name].current)), [])];
        setMode.running = true;
    }

    function notify(summary: string, body: string, icon: string, urgency: string): void {
        Quickshell.execDetached(["notify-send", "-a", "caelestia-shell", "-i", icon, "-u", urgency, summary, body]);
    }

    function notifyWithRestart(summary: string, body: string): void {
        // The summary and body are passed as arguments so that translations are never parsed by bash
        Quickshell.execDetached(["bash", "-c", "action=$(notify-send --app-name=caelestia-shell --wait --icon=system-reboot --action=\"restart=$3\" \"$1\" \"$2\"); [ \"$action\" = restart ] && systemctl reboot", "bash", summary, body, Tr.tr("Restart now")]);
    }

    function reportModeChange(exitCode: int, errorText: string): void {
        if (exitCode === 3)
            notify(Tr.tr("Failed to change GPU mode"), Tr.tr("asus-shutdown, the service that applies it at a restart, is not running"), "dialog-error", "critical");
        else if (exitCode !== 0)
            notify(Tr.tr("Failed to change GPU mode"), errorText.trim().split("\n").pop() || Tr.tr("asusctl exited with code %1").arg(exitCode), "dialog-error", "critical");
        else if (requested.id === currentMode)
            notify(Tr.tr("GPU mode change cancelled"), Tr.tr("Staying on %1").arg(requested.name), "dialog-information", "normal");
        else if (requested.id === "integrated" && offRefused)
            notifyWithRestart(Tr.tr("GPU mode change may be refused"), Tr.tr("Restart the computer to try %1. This version of Linux is likely to refuse it, which leaves it on Hybrid.").arg(requested.name));
        else
            notifyWithRestart(Tr.tr("GPU mode changed"), Tr.tr("Restart the computer to switch to %1.").arg(requested.name));
    }

    // asus-shutdown only logs a setting the kernel refuses, so the first look after a restart is what notices
    function reportRestart(askedId: string): void {
        const asked = allModes.find(mode => mode.id === askedId);
        if (!asked || askedId === currentMode)
            return;
        const current = allModes.find(mode => mode.id === currentMode);
        const reason = askedId === "integrated" && offRefused ? Tr.tr("This version of Linux refuses to turn the dedicated graphics off on this laptop. Linux 6.18 LTS may still allow it.") : Tr.tr("Pick it again and restart once more.");
        notify(Tr.tr("%1 was not applied").arg(asked.name), Tr.tr("The computer is on %1.").arg(current.name) + " " + reason, "dialog-warning", "normal");
    }

    // One line for each setting: its name, what it is, and what asusd has waiting for the next restart, or -1
    function readLines(output: string): void {
        const found = {};
        let asked = "";
        let power = 0;
        for (const line of output.trim().split("\n")) {
            const [name, current, queued] = line.split(" ");
            if (name === "asked")
                asked = current;
            else if (name === "power")
                power = Number(current);
            if (!/^[01]$/.test(current ?? ""))
                continue;
            found[name] = {
                current: Number(current),
                next: /^[01]$/.test(queued ?? "") ? Number(queued) : Number(current)
            };
        }
        dgpuDisable = found.dgpu_disable ?? null;
        gpuMux = found.gpu_mux_mode ?? null;
        offRefused = power > 1;
        probed = true;
        if (asked)
            reportRestart(asked);
    }

    Component.onCompleted: readSettings.running = true

    Process {
        id: readSettings

        // asusctl does not say what is waiting for a restart, so both are asked of asusd itself
        command: ["sh", "-c", `
            get() {
                busctl --system get-property xyz.ljones.Asusd "/xyz/ljones/asus_armoury/$1" xyz.ljones.AsusArmoury "$2" 2>/dev/null | cut -d' ' -f2
            }
            found=
            for name in dgpu_disable gpu_mux_mode; do
                current=$(get "$name" CurrentValue)
                [ -n "$current" ] && found=1 && echo "$name $current $(get "$name" QueuedGpuValue)"
            done
            power=$(cat /sys/class/firmware-attributes/asus-armoury/attributes/dgpu_power_state/current_value 2>/dev/null)
            [ -n "$power" ] && echo "power $power"
            # The mode picked before this restart, said once, and only when asusd could say what it is now
            if [ -n "$found" ] && read -r boot mode 2>/dev/null <"$0" && [ "$boot" != "$(cat /proc/sys/kernel/random/boot_id)" ]; then
                rm -f "$0" && echo "asked $mode"
            fi
            exit 0
        `, root.askedFile]
        stdout: StdioCollector {
            onStreamFinished: root.readLines(text)
        }
    }

    Process {
        id: setMode

        environment: ({
                ASKED_FILE: root.askedFile
            })

        // Takes the mode to look for after the restart, or nothing when a change is being cancelled, then a
        // name, the value to set and the value it has now, for each setting. asusd only keeps what it is
        // given until the computer restarts, and asus-shutdown is what then writes it
        readonly property string script: `
            undo() {
                while [ $# -ge 3 ]; do
                    asusctl armoury set "$1" "$3" >/dev/null 2>&1
                    shift 3
                done
            }
            waiting() {
                busctl --system get-property xyz.ljones.Asusd "/xyz/ljones/asus_armoury/$1" xyz.ljones.AsusArmoury QueuedGpuValue 2>/dev/null | grep -q ' [01]$'
            }
            apply() {
                while [ $# -ge 3 ]; do
                    asusctl armoury set "$1" "$2" >/dev/null || return
                    if waiting "$1" && ! systemctl is-active --quiet asus-shutdown.service; then
                        return 3
                    fi
                    shift 3
                done
            }
            mode=$1
            shift
            apply "$@"
            code=$?
            [ $code -eq 0 ] || undo "$@"
            rm -f "$ASKED_FILE"
            if [ $code -eq 0 ] && [ -n "$mode" ]; then
                mkdir -p "\${ASKED_FILE%/*}" && echo "$(cat /proc/sys/kernel/random/boot_id) $mode" >"$ASKED_FILE"
            fi
            exit $code
        `

        stderr: StdioCollector {
            id: setModeError
        }
        onExited: exitCode => {
            root.reportModeChange(exitCode, setModeError.text);
            readSettings.running = true;
        }
    }
}
