pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts

import org.kde.kirigami as Kirigami
import org.kde.plasma.plasmoid
import org.kde.taskmanager as TaskManager

PlasmoidItem {
    id: root

    preferredRepresentation: fullRepresentation
    Plasmoid.backgroundHints: "NoBackground"

    function getLaunchers() {
        var raw = Plasmoid.configuration.launchers
        var out = []
        if (raw && raw.length !== undefined) {
            for (var i = 0; i < raw.length; i++) {
                if (raw[i]) out.push(String(raw[i]))
            }
        }
        return out
    }

    TaskManager.VirtualDesktopInfo {
        id: virtualDesktopInfo
    }

    TaskManager.ActivityInfo {
        id: activityInfo
    }

    TaskManager.TasksModel {
        id: tasksModel
        virtualDesktop: virtualDesktopInfo.currentDesktop
        activity: activityInfo.currentActivity
        filterByVirtualDesktop: false
        filterByActivity: true
        groupMode: TaskManager.TasksModel.GroupApplications
        sortMode: TaskManager.TasksModel.SortManual
        Component.onCompleted: launcherList = root.getLaunchers()
        onLauncherListChanged: {
            var arr = []
            for (var i = 0; i < launcherList.length; i++) {
                arr.push(String(launcherList[i]))
            }
            Plasmoid.configuration.launchers = arr
        }
    }

    function desktopNumberFor(virtualDesktops, isOnAll) {
        if (isOnAll) return 0
        var cur = virtualDesktopInfo.currentDesktop
        var ids = virtualDesktopInfo.desktopIds
        if (!virtualDesktops || virtualDesktops.length === undefined) return 0
        for (var i = 0; i < virtualDesktops.length; i++) {
            if (virtualDesktops[i] === cur) return 0 // on current desktop
        }
        if (virtualDesktops.length > 0 && ids && ids.length !== undefined) {
            for (var j = 0; j < ids.length; j++) {
                if (ids[j] === virtualDesktops[0]) return j + 1
            }
        }
        return 0
    }

    fullRepresentation: RowLayout {
        id: taskRow
        spacing: 8
        Layout.minimumWidth: implicitWidth
        Layout.preferredWidth: implicitWidth
        Layout.minimumHeight: 44
        Layout.preferredHeight: 44

        Repeater {
            model: tasksModel

            delegate: Item {
                id: taskItem
                required property int index
                required property var model

                readonly property bool isWindow: Boolean(model.IsWindow)
                readonly property bool isActive: Boolean(model.IsActive)
                readonly property bool isLauncher: Boolean(model.IsLauncher)
                readonly property int otherVd: isWindow ? root.desktopNumberFor(model.VirtualDesktops, Boolean(model.IsOnAllVirtualDesktops)) : 0

                Layout.preferredWidth: 42
                Layout.preferredHeight: 44

                // Soft drop shadow under white circle
                Rectangle {
                    anchors.centerIn: parent
                    anchors.verticalCenterOffset: 0
                    width: 34
                    height: 34
                    radius: 17
                    color: "#000000"
                    opacity: 0.12
                }

                // White circular icon backdrop
                Rectangle {
                    id: iconCircle
                    anchors.centerIn: parent
                    anchors.verticalCenterOffset: -1
                    width: 34
                    height: 34
                    radius: 17
                    color: taskMouse.containsMouse ? "#F0F4F9" : "#FFFFFF"

                    Behavior on color { ColorAnimation { duration: 120 } }

                    Kirigami.Icon {
                        anchors.centerIn: parent
                        width: 22
                        height: 22
                        source: model.decoration || "application-x-executable"
                    }
                }

                // Bottom Status Indicator:
                // 1) Active: long dark pill
                // 2) Open on current desktop: short grey pill
                // 3) Open only on another virtual desktop: compact VD number badge
                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: 0
                    visible: taskItem.isWindow && taskItem.otherVd === 0
                    width: taskItem.isActive ? 14 : 6
                    height: 3
                    radius: 1.5
                    color: taskItem.isActive ? "#1F1F1F" : "#5F6368"

                    Behavior on width { NumberAnimation { duration: 140 } }
                }

                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: -1
                    visible: taskItem.isWindow && taskItem.otherVd > 0
                    width: 14
                    height: 13
                    radius: 6.5
                    color: "#0B57D0"

                    Text {
                        anchors.centerIn: parent
                        text: String(taskItem.otherVd)
                        font.pixelSize: 9
                        font.weight: Font.Bold
                        color: "#FFFFFF"
                    }
                }

                MouseArea {
                    id: taskMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
                    cursorShape: Qt.PointingHandCursor
                    onClicked: function(mouse) {
                        var idx = tasksModel.index(taskItem.index, 0)
                        if (mouse.button === Qt.RightButton) {
                            ctxMenu.popup()
                        } else if (mouse.button === Qt.MiddleButton) {
                            tasksModel.requestNewInstance(idx)
                        } else {
                            if (taskItem.isActive) {
                                tasksModel.requestToggleMinimized(idx)
                            } else {
                                tasksModel.requestActivate(idx)
                            }
                        }
                    }
                }

                QQC2.Menu {
                    id: ctxMenu
                    QQC2.MenuItem {
                        text: "Nouvelle fenêtre"
                        onTriggered: tasksModel.requestNewInstance(tasksModel.index(taskItem.index, 0))
                    }
                    QQC2.MenuItem {
                        text: taskItem.isLauncher ? "Retirer de l'étagère" : "Épingler à l'étagère"
                        onTriggered: {
                            var url = model.LauncherUrlWithoutIcon
                            if (url) {
                                if (taskItem.isLauncher) tasksModel.requestRemoveLauncher(url)
                                else tasksModel.requestAddLauncher(url)
                            }
                        }
                    }
                    QQC2.MenuItem {
                        text: "Fermer"
                        enabled: taskItem.isWindow
                        onTriggered: tasksModel.requestClose(tasksModel.index(taskItem.index, 0))
                    }
                }
            }
        }
    }
}
