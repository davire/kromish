import QtQuick

import org.kde.notificationmanager as NMNotifications
import org.kde.taskmanager as TaskManager

// Leads from a notification to the application that sent it.
Item {
    id: opener

    required property var notificationsModel
    required property var trayModel

    visible: false

    // Windows of every desktop and activity, one row each
    TaskManager.TasksModel {
        id: windows
        groupMode: TaskManager.TasksModel.GroupDisabled
    }

    function canOpen(notification) {
        return Boolean(notification.hasDefaultAction) || trayModel.isApplication(notification.desktopEntry || "")
    }

    // The application's own action comes first: it knows which conversation or file is concerned.
    // Otherwise its most recent window is shown, or the application is started.
    function open(row, notification) {
        var index = notificationsModel.index(row, 0)
        if (notification.hasDefaultAction) {
            var keep = notification.resident
            notificationsModel.invokeDefaultAction(index, keep ? NMNotifications.Notifications.None : NMNotifications.Notifications.Close)
            return
        }
        if (!canOpen(notification)) return
        showApplication("applications:" + notification.desktopEntry + ".desktop")
        notificationsModel.close(index)
    }

    function showApplication(launcherUrl) {
        windows.launcherList = [launcherUrl] // gives a row to start the application when it has no window
        var roles = TaskManager.AbstractTasksModel
        var best = null
        var bestTime = -1
        for (var i = 0; i < windows.count; i++) {
            var index = windows.index(i, 0)
            if (String(windows.data(index, roles.LauncherUrlWithoutIcon)).toLowerCase() !== launcherUrl.toLowerCase()) continue
            var isWindow = windows.data(index, roles.IsWindow)
            var time = isWindow ? Number(windows.data(index, roles.LastActivated) || 0) : -1
            if (best === null || time > bestTime) {
                best = index
                bestTime = time
            }
        }
        if (best !== null) windows.requestActivate(best)
        windows.launcherList = []
    }
}
