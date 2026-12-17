pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts

import org.kde.kirigami as Kirigami
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.plasmoid
import org.kde.taskmanager as TaskManager
import org.kromish.tray as KromishTray

PlasmoidItem {
    id: root

    preferredRepresentation: fullRepresentation
    Plasmoid.backgroundHints: "NoBackground"
    readonly property bool isDark: Kirigami.Theme.backgroundColor.hslLightness < 0.5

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

    KromishTray.TrayModel {
        id: shortcutHelper
        Component.onCompleted: enableTaskShortcuts()
        onTaskShortcutTriggered: function(idx) {
            if (idx >= 0 && idx < tasksModel.count) {
                tasksModel.requestNewInstance(tasksModel.index(idx, 0))
            }
        }
    }

    TaskManager.TasksModel {
        id: tasksModel
        virtualDesktop: virtualDesktopInfo.currentDesktop
        activity: activityInfo.currentActivity
        filterByVirtualDesktop: false
        filterByActivity: true
        groupMode: TaskManager.TasksModel.GroupApplications
        sortMode: TaskManager.TasksModel.SortManual
        separateLaunchers: true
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

    fullRepresentation: Item {
        id: tasksContainer
        Layout.fillWidth: true
        Layout.minimumWidth: taskRow.implicitWidth
        Layout.minimumHeight: 44
        Layout.preferredHeight: 44

        function pinnedSplitIndex() {
            for (var i = 0; i < tasksModel.count; i++) {
                var child = taskRepeater.itemAt(i)
                if (child && !child.isPinned) return i
            }
            return tasksModel.count
        }

        QtObject {
            id: dragState
            property bool active: false
            property int fromIndex: -1
            property int minSlot: 0
            property int maxSlot: 0
            property int dropSlot: 0
            property real ghostX: 0
            property var iconSource: "application-x-executable"
        }

        MouseArea {
            anchors.fill: parent
            z: -1
            onPressed: ctxDialog.visible = false
        }

        RowLayout {
            id: taskRow
            anchors.centerIn: parent
            spacing: 8

            Repeater {
            id: taskRepeater
            model: tasksModel

            delegate: Item {
                id: taskItem
                required property int index
                required property var model

                readonly property bool isWindow: Boolean(model.IsWindow)
                readonly property bool isActive: Boolean(model.IsActive)
                readonly property bool isLauncher: Boolean(model.IsLauncher)
                readonly property var itemUrl: model.LauncherUrlWithoutIcon || model.LauncherUrl || ""
                readonly property bool isPinned: Boolean(isLauncher || (itemUrl && tasksModel.launcherPosition(itemUrl) !== -1))
                readonly property int otherVd: isWindow ? root.desktopNumberFor(model.VirtualDesktops, Boolean(model.IsOnAllVirtualDesktops)) : 0

                Layout.preferredWidth: 42
                Layout.preferredHeight: 44
                opacity: (dragState.active && dragState.fromIndex === taskItem.index) ? 0.3 : 1.0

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
                    color: taskItem.isActive ? (root.isDark ? "#E3E3E3" : "#1F1F1F") : (root.isDark ? "#9AA0A6" : "#5F6368")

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
                    cursorShape: dragging ? Qt.ClosedHandCursor : Qt.PointingHandCursor
                    property real pressX: 0
                    property bool dragging: false

                    onPressed: function(mouse) {
                        if (mouse.button === Qt.LeftButton) {
                            pressX = mouse.x
                            dragging = false
                        }
                    }

                    onPositionChanged: function(mouse) {
                        if (!(pressed && (pressedButtons & Qt.LeftButton))) return
                        if (!dragging && Math.abs(mouse.x - pressX) > 10) {
                            dragging = true
                            dragState.active = true
                            dragState.fromIndex = taskItem.index
                            dragState.iconSource = model.decoration || "application-x-executable"
                            var split = tasksContainer.pinnedSplitIndex()
                            if (taskItem.isPinned) {
                                dragState.minSlot = 0
                                dragState.maxSlot = split
                            } else {
                                dragState.minSlot = split
                                dragState.maxSlot = tasksModel.count
                            }
                        }
                        if (dragging) {
                            var cx = mapToItem(tasksContainer, mouse.x, 0).x
                            dragState.ghostX = Math.max(20, Math.min(tasksContainer.width - 20, cx))
                            var rx = mapToItem(taskRow, mouse.x, 0).x
                            var rawSlot = Math.round(rx / 50)
                            dragState.dropSlot = Math.max(dragState.minSlot, Math.min(dragState.maxSlot, rawSlot))
                        }
                    }

                    onReleased: function(mouse) {
                        if (dragging) {
                            var from = dragState.fromIndex
                            var slot = dragState.dropSlot
                            var to = slot > from ? slot - 1 : slot
                            var minIdx = dragState.minSlot
                            var maxIdx = Math.max(minIdx, dragState.maxSlot - 1)
                            to = Math.max(minIdx, Math.min(maxIdx, to))
                            dragging = false
                            dragState.active = false
                            if (from >= 0 && to !== from) {
                                tasksModel.move(from, to)
                            }
                            return
                        }
                        if (mouse.button === Qt.LeftButton) {
                            ctxDialog.visible = false
                            var idx = tasksModel.index(taskItem.index, 0)
                            if (taskItem.isActive) {
                                tasksModel.requestToggleMinimized(idx)
                            } else {
                                tasksModel.requestActivate(idx)
                            }
                        }
                    }

                    onCanceled: {
                        dragging = false
                        dragState.active = false
                    }

                    onClicked: function(mouse) {
                        var idx = tasksModel.index(taskItem.index, 0)
                        if (mouse.button === Qt.RightButton) {
                            root.openContextMenu(taskItem, taskItem.index, taskItem.isWindow, taskItem.isPinned, taskItem.itemUrl)
                        } else if (mouse.button === Qt.MiddleButton) {
                            ctxDialog.visible = false
                            tasksModel.requestNewInstance(idx)
                        }
                    }
                }
            }
        }
        }

        // Vertical "|" drop position marker
        Rectangle {
            id: dropMarker
            visible: dragState.active
            x: taskRow.x + dragState.dropSlot * 50 - 5
            y: 6
            width: 3
            height: 30
            radius: 1.5
            color: root.isDark ? "#A8C7FA" : "#0B57D0"
            z: 90
        }

        // Floating task icon following the cursor
        Rectangle {
            id: dragGhost
            visible: dragState.active
            x: dragState.ghostX - 17
            y: 4
            width: 34
            height: 34
            radius: 17
            scale: 1.08
            color: "#FFFFFF"
            border.width: 2
            border.color: root.isDark ? "#A8C7FA" : "#0B57D0"
            z: 100

            Kirigami.Icon {
                anchors.centerIn: parent
                width: 22
                height: 22
                source: dragState.iconSource
            }
        }
    }

    function openContextMenu(targetItem, idx, isWin, isPinnedFlag, url) {
        if (ctxDialog.visible && ctxDialog.visualParent === targetItem) {
            ctxDialog.visible = false
            return
        }
        ctxDialog.visible = false
        ctxDialog.visualParent = targetItem
        ctxDialog.taskIndex = idx
        ctxDialog.isWindow = isWin
        ctxDialog.isLauncher = isPinnedFlag
        ctxDialog.launcherUrl = url
        ctxOpenTimer.restart()
    }

    Timer {
        id: ctxOpenTimer
        interval: 40
        repeat: false
        onTriggered: {
            ctxDialog.visible = true
            ctxDialog.requestActivate()
        }
    }

    PlasmaCore.Dialog {
        id: ctxDialog
        type: PlasmaCore.Dialog.PopupMenu
        flags: Qt.Popup
        hideOnWindowDeactivate: true
        location: PlasmaCore.Types.BottomEdge

        property int taskIndex: -1
        property bool isWindow: false
        property bool isLauncher: false
        property var launcherUrl: ""

        mainItem: ColumnLayout {
            width: 210
            spacing: 2

            Repeater {
                model: [
                    { id: "new", label: "Nouvelle fenêtre", icon: "window-new", enabled: true },
                    { id: "pin", label: ctxDialog.isLauncher ? "Retirer de l'étagère" : "Épingler à l'étagère", icon: ctxDialog.isLauncher ? "window-unpin" : "window-pin", enabled: true },
                    { id: "close", label: "Fermer", icon: "window-close", enabled: ctxDialog.isWindow }
                ]

                delegate: Rectangle {
                    required property var modelData
                    Layout.fillWidth: true
                    Layout.preferredHeight: 38
                    radius: 12
                    visible: modelData.enabled
                    color: rowMouse.containsMouse ? "#E1E6EC" : "transparent"

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 10
                        anchors.rightMargin: 10
                        spacing: 10

                        Kirigami.Icon {
                            Layout.preferredWidth: 18
                            Layout.preferredHeight: 18
                            source: modelData.icon
                        }

                        Text {
                            Layout.fillWidth: true
                            text: modelData.label
                            font.pixelSize: 13
                            color: "#1F1F1F"
                        }
                    }

                    MouseArea {
                        id: rowMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            ctxDialog.visible = false
                            var idx = tasksModel.index(ctxDialog.taskIndex, 0)
                            if (modelData.id === "new") {
                                tasksModel.requestNewInstance(idx)
                            } else if (modelData.id === "pin") {
                                if (ctxDialog.launcherUrl && String(ctxDialog.launcherUrl).length > 0) {
                                    if (ctxDialog.isLauncher) {
                                        if (!tasksModel.requestRemoveLauncherFromActivity(ctxDialog.launcherUrl, activityInfo.currentActivity)) {
                                            tasksModel.requestRemoveLauncher(ctxDialog.launcherUrl)
                                        }
                                    } else {
                                        if (!tasksModel.requestAddLauncherToActivity(ctxDialog.launcherUrl, activityInfo.currentActivity)) {
                                            tasksModel.requestAddLauncher(ctxDialog.launcherUrl)
                                        }
                                    }
                                }
                            } else if (modelData.id === "close") {
                                tasksModel.requestClose(idx)
                            }
                        }
                    }
                }
            }
        }
    }
}
