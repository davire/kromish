import QtQuick
import org.kromish.tray

// Like plasmashell: several widgets, each with its own TrayModel. One of them turns the inhibition off.
Item {
    TrayModel { id: launcher }
    TrayModel { id: tasks }
    TrayModel { id: status }

    function report(label) {
        console.log("STATE", label, launcher.screenLockInhibited, tasks.screenLockInhibited, status.screenLockInhibited)
    }

    Timer { interval: 700; running: true; onTriggered: { parent.report("start"); status.screenLockInhibited = false } }
    Timer { interval: 1200; running: true; onTriggered: { parent.report("off"); tasks.screenLockInhibited = true } }
    Timer { interval: 1700; running: true; onTriggered: parent.report("on") }
    Timer { interval: 2200; running: true; onTriggered: Qt.quit() }
}
