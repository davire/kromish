import QtQuick

import org.kde.notificationmanager as NMNotifications

// "Do not disturb". Plasma's own notification widget usually applies it, and tells the applications;
// Kromish replaces that widget, so the job is done here. The setting itself is shared with Plasma.
Item {
    id: dnd

    required property date now

    readonly property date until: settings.notificationsInhibitedUntil
    readonly property bool active: (!isNaN(until) && now < until) || settings.notificationsInhibitedByApplication

    visible: false

    NMNotifications.Settings {
        id: settings
        live: true // also follows changes made in System Settings
    }

    Binding {
        target: NMNotifications.Server
        property: "inhibited"
        value: dnd.active
    }

    function toggle() {
        if (active) {
            clear()
        } else {
            // No end, the way Plasma writes it: a date far away
            var end = new Date()
            end.setFullYear(end.getFullYear() + 1)
            setUntil(end)
        }
    }

    function setUntil(endDate) {
        settings.notificationsInhibitedUntil = endDate
        settings.save()
    }

    function clear() {
        settings.notificationsInhibitedUntil = undefined
        settings.revokeApplicationInhibitions()
        settings.save()
    }

    // Whether a notification of this urgency may still show up
    function lets(urgency) {
        return !active || (settings.criticalPopupsInDoNotDisturbMode && urgency === NMNotifications.Notifications.CriticalUrgency)
    }
}
