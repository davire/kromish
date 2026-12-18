import QtQuick
import org.kromish.tray

// Icon chosen for a task bar entry. The pid of a running fake application comes after "--".
// Prints "FALLBACK", "REAL" and "EMPTY", each followed by the icon name returned.
Item {
    TrayModel { id: tray }

    Component.onCompleted: {
        var pid = Number(Qt.application.arguments[Qt.application.arguments.indexOf("--") + 1])
        console.log("FALLBACK", tray.resolveTaskIcon("xorg", pid))
        console.log("REAL", tray.resolveTaskIcon("firefox", pid))
        console.log("EMPTY", tray.resolveTaskIcon("", 0))
        Qt.callLater(Qt.quit)
    }
}
