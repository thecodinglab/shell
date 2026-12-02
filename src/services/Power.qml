pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// The ways out of the session, and the one way to keep it up.
//
// The actions go through logind and hyprland's own idle daemon rather than
// through the shell: locking asks logind to lock the session, which hypridle
// answers with hyprlock, and sleeping asks logind to suspend, which hypridle
// locks ahead of. So whatever the session is set up to do on a lid closing,
// a keybind, or a timeout, a press here does the same thing.
//
// `awake` is the inhibitor: while it is set, the shell holds a logind sleep
// inhibitor, so the machine stays up for whatever runs on it or reaches it
// over the network, but the idle daemon still locks the screen and turns it
// off. The suspend on its timeout is refused while the lock is held. It is a
// request, not a lock: sleeping from here lets go of it first.
Singleton {
    id: root

    property bool awake: false

    // a suspend asked for while the inhibitor was held, made once it is gone
    property bool suspending: false

    function lock(): void {
        Quickshell.execDetached(["loginctl", "lock-session"]);
    }

    // logind refuses to suspend past a block inhibitor, even this user's own,
    // without an administrator saying so, and letting go of it takes a moment:
    // ask once the inhibitor has exited rather than racing it
    function suspend(): void {
        if (inhibitor.running) {
            root.suspending = true;
            root.awake = false;
        } else {
            Quickshell.execDetached(["systemctl", "suspend"]);
        }
    }

    function reboot(): void {
        Quickshell.execDetached(["systemctl", "reboot"]);
    }

    function poweroff(): void {
        Quickshell.execDetached(["systemctl", "poweroff"]);
    }

    onAwakeChanged: inhibitor.running = root.awake

    // The lock is held for as long as the command under systemd-inhibit runs.
    // `cat` reads the pipe to the shell and only ends when it closes, so a
    // shell that dies or is restarted can't leave the machine unable to sleep
    // behind a switch that reads off.
    Process {
        id: inhibitor

        command: ["systemd-inhibit", "--what=sleep", "--mode=block", "--who=Shell", "--why=Stay awake", "cat"]
        stdinEnabled: true

        onExited: {
            // ended on its own: the machine is not being kept up any more, so
            // the switch shouldn't say it is
            root.awake = false;

            if (root.suspending) {
                root.suspending = false;
                Quickshell.execDetached(["systemctl", "suspend"]);
            }
        }
    }
}
