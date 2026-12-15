pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts

import org.kde.notificationmanager as NMNotifications
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.networkmanagement as PlasmaNM
import org.kde.plasma.plasma5support as P5Support
import org.kde.plasma.plasmoid

PlasmoidItem {
    id: root

    preferredRepresentation: compactRepresentation

    property string activeView: "quicksettings" // quicksettings, calendar, notifications, phonehub
    property date currentTime: new Date()

    readonly property var shortMonths: [
        "janv.", "févr.", "mars", "avr.", "mai", "juin",
        "juil.", "août", "sept.", "oct.", "nov.", "déc."
    ]

    function toggleView(viewName) {
        if (root.expanded && root.activeView === viewName) {
            root.expanded = false
        } else {
            root.activeView = viewName
            root.expanded = true
        }
    }

    Timer {
        interval: 1000
        running: true
        repeat: true
        onTriggered: root.currentTime = new Date()
    }

    P5Support.DataSource {
        id: executable
        engine: "executable"
        connectedSources: []
        onNewData: function(sourceName, data) {
            disconnectSource(sourceName)
        }
    }

    NMNotifications.Notifications {
        id: notificationsModel
        showExpired: true
        showDismissed: false
    }

    PlasmaNM.EnabledConnections { id: nmEnabled }

    // ========================
    // SHELF STATUS AREA PILLS
    // ========================
    compactRepresentation: RowLayout {
        id: shelfRow
        spacing: 6
        Layout.minimumWidth: implicitWidth
        Layout.minimumHeight: 36

        // 1. Phone Hub Pill
        Rectangle {
            Layout.preferredWidth: 34
            Layout.preferredHeight: 32
            radius: 16
            color: (root.expanded && root.activeView === "phonehub") ? "#A8C7FA" : (phMouse.containsMouse ? "#D0D7E0" : "#DCE2E9")

            Behavior on color { ColorAnimation { duration: 130 } }

            ChromeIcons {
                anchors.centerIn: parent
                name: "phone"
                size: 16
                color: (root.expanded && root.activeView === "phonehub") ? "#041E49" : "#1F1F1F"
            }

            MouseArea {
                id: phMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.toggleView("phonehub")
            }
        }

        // 2. Notification Counter Pill
        Rectangle {
            Layout.preferredWidth: 32
            Layout.preferredHeight: 32
            radius: 16
            visible: notificationsModel.count > 0 || (root.expanded && root.activeView === "notifications")
            color: (root.expanded && root.activeView === "notifications") ? "#A8C7FA" : (notifPillMouse.containsMouse ? "#D0D7E0" : "#DCE2E9")

            Behavior on color { ColorAnimation { duration: 130 } }

            Rectangle {
                anchors.centerIn: parent
                width: 18
                height: 18
                radius: 9
                color: "#1F1F1F"
                Text {
                    anchors.centerIn: parent
                    text: notificationsModel.count > 9 ? "9+" : String(notificationsModel.count)
                    font.pixelSize: 10
                    font.weight: Font.Bold
                    color: "#FFFFFF"
                }
            }

            MouseArea {
                id: notifPillMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.toggleView("notifications")
            }
        }

        // 3. Date Pill ("15 déc.")
        Rectangle {
            Layout.preferredWidth: dateLabel.implicitWidth + 20
            Layout.preferredHeight: 32
            radius: 16
            color: (root.expanded && root.activeView === "calendar") ? "#A8C7FA" : (dateMouse.containsMouse ? "#D0D7E0" : "#DCE2E9")

            Behavior on color { ColorAnimation { duration: 130 } }

            Text {
                id: dateLabel
                anchors.centerIn: parent
                text: root.currentTime.getDate() + " " + root.shortMonths[root.currentTime.getMonth()]
                font.pixelSize: 12
                font.weight: Font.Medium
                color: (root.expanded && root.activeView === "calendar") ? "#041E49" : "#1F1F1F"
            }

            MouseArea {
                id: dateMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.toggleView("calendar")
            }
        }

        // 4. Time + Wi-Fi + Battery Pill
        Rectangle {
            Layout.preferredWidth: sysRow.implicitWidth + 20
            Layout.preferredHeight: 32
            radius: 16
            color: (root.expanded && root.activeView === "quicksettings") ? "#A8C7FA" : (sysMouse.containsMouse ? "#D0D7E0" : "#DCE2E9")

            Behavior on color { ColorAnimation { duration: 130 } }

            RowLayout {
                id: sysRow
                anchors.centerIn: parent
                spacing: 6

                Text {
                    text: Qt.formatTime(root.currentTime, "HH:mm")
                    font.pixelSize: 12
                    font.weight: Font.Medium
                    color: (root.expanded && root.activeView === "quicksettings") ? "#041E49" : "#1F1F1F"
                }

                ChromeIcons {
                    name: nmEnabled.wirelessEnabled ? "wifi" : "wifi-off"
                    size: 15
                    color: (root.expanded && root.activeView === "quicksettings") ? "#041E49" : "#1F1F1F"
                }

                ChromeIcons {
                    name: "battery"
                    size: 15
                    color: (root.expanded && root.activeView === "quicksettings") ? "#041E49" : "#1F1F1F"
                }
            }

            MouseArea {
                id: sysMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.toggleView("quicksettings")
            }
        }
    }

    // ========================
    // POPUP CARD REPRESENTATION
    // ========================
    fullRepresentation: Item {
        id: popupRoot
        implicitWidth: 408
        implicitHeight: root.activeView === "calendar" ? 410 : (root.activeView === "phonehub" ? 370 : 440)
        Layout.minimumWidth: 390
        Layout.minimumHeight: 340
        Layout.preferredWidth: 408
        Layout.preferredHeight: implicitHeight

        QuickSettingsView {
            anchors.fill: parent
            anchors.margins: 14
            visible: root.activeView === "quicksettings"
            onCloseRequested: root.expanded = false
            onRunCommand: function(cmd) { executable.connectSource(cmd) }
        }

        CalendarView {
            anchors.fill: parent
            anchors.margins: 16
            visible: root.activeView === "calendar"
        }

        NotificationsView {
            anchors.fill: parent
            anchors.margins: 14
            visible: root.activeView === "notifications"
            notificationsModel: notificationsModel
        }

        PhoneHubView {
            anchors.fill: parent
            anchors.margins: 16
            visible: root.activeView === "phonehub"
            onCloseRequested: root.expanded = false
            onRunCommand: function(cmd) { executable.connectSource(cmd) }
        }
    }
}
