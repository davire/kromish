import QtQuick
import org.kromish.tray

// Refreshes the recent files of a fake phone, and logs whether a refresh is under way at each step
Item {
    PhoneHelper {
        id: phone
        onRecentFilesUpdated: function(deviceId) {
            var state = phone.sftpState(deviceId)
            console.log("STEP", state, phone.isRefreshing(deviceId), phone.recentFiles(deviceId).length)
            if (state === "ready" || state === "unavailable") Qt.callLater(Qt.quit)
        }
    }
    Component.onCompleted: phone.refreshRecentFiles(Qt.application.arguments[Qt.application.arguments.length - 1], true)
    Timer { interval: 9000; running: true; onTriggered: Qt.quit() }
}
