// Starts apps outside quickshell.service. Each gets its own systemd scope, so
// its memory, logs and OOM kills are its own rather than the shell's.
pragma Singleton
import Quickshell
import QtQuick

Singleton {
    id: root

    function run(command, workingDirectory) {
        const scoped = ["systemd-run", "--user", "--scope", "--quiet", "--collect",
            "--slice=app.slice", "--"];
        for (let i = 0; i < command.length; i++)
            scoped.push(String(command[i]));
        const context = { command: scoped };
        if (workingDirectory)
            context.workingDirectory = String(workingDirectory);
        Quickshell.execDetached(context);
    }

    // Stays open at the end, so a failed build can be read.
    readonly property var rebuild: ["ghostty", "-e", "bash", "-lc",
        "nh os switch ~/nixos; code=$?; echo; read -rsn1 -p \"$([ $code = 0 ] && echo Done || echo \"Failed ($code)\"). Press any key to close.\""]

    // DesktopEntry.execute() ignores Terminal=true, so open the terminal here.
    function entry(app) {
        if (!app || !app.command || app.command.length === 0)
            return;
        const command = [];
        if (app.runInTerminal)
            command.push("ghostty", "-e");
        for (let i = 0; i < app.command.length; i++)
            command.push(app.command[i]);
        root.run(command, app.workingDirectory);
    }
}
