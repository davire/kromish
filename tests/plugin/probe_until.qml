import QtQuick
import org.kromish.tray

// The end time comes from the settings file: past or near, depending on the test
Item {
    TrayModel {
        id: tray
        onScreenLockInhibitedChanged: if (!screenLockInhibited) { console.log("ENDED"); Qt.callLater(Qt.quit) }
    }
    Component.onCompleted: console.log("START", tray.screenLockInhibited)
    Timer { interval: 9000; running: true; onTriggered: Qt.quit() }
    Timer { interval: 300; running: !tray.screenLockInhibited; onTriggered: Qt.quit() }
}
