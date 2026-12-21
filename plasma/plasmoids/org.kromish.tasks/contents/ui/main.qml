pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import QtQml.Models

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
    Binding { target: KromishTray.Theme; property: "isDark"; value: root.isDark }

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

    // Bumped whenever the answer of isPinnedHere() may change: QML cannot track function calls by itself.
    property int launcherRevision: 0

    // Pinned *in the current activity*. launcherPosition() alone is not enough: it also finds
    // launchers that are only pinned in other activities.
    function isPinnedHere(isLauncher, url) {
        if (isLauncher) return true
        if (!url || tasksModel.launcherPosition(url) < 0) return false
        var activities = tasksModel.launcherActivities(url)
        for (var i = 0; i < activities.length; i++) {
            var id = String(activities[i])
            if (id === "00000000-0000-0000-0000-000000000000" || id === activityInfo.currentActivity) return true
        }
        return false
    }

    function setPinned(url, pinned) {
        if (!url || String(url).length === 0 || pinned === isPinnedHere(false, url)) return
        // With a single activity, libtaskmanager silently ignores a removal limited to that activity
        var perActivity = activityInfo.runningActivities().length > 1
        if (pinned) {
            if (!perActivity || !tasksModel.requestAddLauncherToActivity(url, activityInfo.currentActivity)) tasksModel.requestAddLauncher(url)
        } else if (!perActivity || !tasksModel.requestRemoveLauncherFromActivity(url, activityInfo.currentActivity)) {
            tasksModel.requestRemoveLauncher(url)
        }
    }

    // Tells the launcher which apps are pinned here, and applies what its menu asks for
    KromishTray.ShelfPins {
        id: shelfPins
        onPinRequested: function(launcherUrl, pinned) { root.setPinned(launcherUrl, pinned) }
    }

    onLauncherRevisionChanged: shelfPins.publish(pinnedHere())

    // Launcher URLs pinned in the current activity, in shelf order
    function pinnedHere() {
        var pins = []
        for (var i = 0; i < tasksModel.launcherList.length; i++) {
            // Entries look like "[activity,…]\napplications:app.desktop", or just the URL
            var url = String(tasksModel.launcherList[i]).split("\n").pop()
            if (isPinnedHere(false, url)) pins.push(url)
        }
        return pins
    }

    TaskManager.VirtualDesktopInfo {
        id: virtualDesktopInfo
    }

    TaskManager.ActivityInfo {
        id: activityInfo
        onCurrentActivityChanged: {
            root.launcherRevision++
            Qt.callLater(root.sortRequested)
        }
    }

    KromishTray.TrayModel {
        id: shortcutHelper
        Component.onCompleted: enableTaskShortcuts()
        onTaskShortcutTriggered: function(idx) { root.newInstanceRequested(idx) }
    }

    TaskManager.TasksModel {
        id: tasksModel
        virtualDesktop: virtualDesktopInfo.currentDesktop
        activity: activityInfo.currentActivity
        filterByVirtualDesktop: false
        filterByActivity: !Plasmoid.configuration.showAllActivities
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
            root.launcherRevision++
            Qt.callLater(root.sortRequested)
        }
        onRowsInserted: Qt.callLater(root.sortRequested)
        onRowsRemoved: Qt.callLater(root.sortRequested)
        onModelReset: Qt.callLater(root.sortRequested)
        onLayoutChanged: Qt.callLater(root.sortRequested)
    }

    signal sortRequested()
    signal newInstanceRequested(int position)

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

    // Apps the user wants to notice: the shelf is outlined in red while one of them is in front
    function isSignaled(url) {
        return (Plasmoid.configuration.signaledApps || []).indexOf(String(url)) !== -1
    }

    function toggleSignaled(url) {
        var rest = []
        var apps = Plasmoid.configuration.signaledApps || []
        for (var i = 0; i < apps.length; i++) {
            if (apps[i] !== String(url)) rest.push(apps[i])
        }
        Plasmoid.configuration.signaledApps = isSignaled(url) ? rest : rest.concat(String(url))
    }

    readonly property bool signaledAppInFront: {
        var active = tasksModel.activeTask
        return active.valid && isSignaled(tasksModel.data(active, TaskManager.AbstractTasksModel.LauncherUrlWithoutIcon))
    }

    function taskPid(row, modelPid) {
        if (modelPid > 0) return modelPid
        var task = tasksModel.index(row, 0)
        if (!task.valid || tasksModel.rowCount(task) <= 0) return 0
        return Number(tasksModel.data(tasksModel.index(0, 0, task), TaskManager.AbstractTasksModel.AppPid) || 0)
    }

    // Windows behind a task, most recent first
    function windowsOf(row) {
        var roles = TaskManager.AbstractTasksModel
        var task = tasksModel.index(row, 0)
        var count = tasksModel.rowCount(task)
        var list = []
        for (var i = 0; i < Math.max(1, count); i++) {
            var index = count > 0 ? tasksModel.index(i, 0, task) : task
            if (!tasksModel.data(index, roles.IsWindow)) continue
            var onAll = Boolean(tasksModel.data(index, roles.IsOnAllVirtualDesktops))
            var desktops = tasksModel.data(index, roles.VirtualDesktops) || []
            var position = virtualDesktopInfo.desktopIds.indexOf(desktops[0])
            list.push({
                modelIndex: count > 0 ? tasksModel.makePersistentModelIndex(row, i) : tasksModel.makePersistentModelIndex(row),
                title: tasksModel.data(index, Qt.DisplayRole) || "",
                active: Boolean(tasksModel.data(index, roles.IsActive)),
                calling: Boolean(tasksModel.data(index, roles.IsDemandingAttention)),
                minimized: Boolean(tasksModel.data(index, roles.IsMinimized)),
                onCurrentDesktop: onAll || Array.from(desktops).indexOf(virtualDesktopInfo.currentDesktop) !== -1,
                desktop: onAll ? i18n("All desktops") : (virtualDesktopInfo.desktopNames[position] || ""),
                lastActivated: Number(tasksModel.data(index, roles.LastActivated) || 0)
            })
        }
        return list.sort(function(a, b) { return (b.active - a.active) || (b.lastActivated - a.lastActivated) })
    }

    // Click on an icon: start the app, show its window (the one asking for attention first), or give the choice when it is already in front.
    // KDE ignores activation requests on a group, so one of its windows must be named.
    function clickTask(item) {
        var task = tasksModel.index(item.modelRow, 0)
        var windows = windowsOf(item.modelRow)
        var calling = windows.find(function(w) { return w.calling && !w.active })
        if (windows.length === 0) {
            tasksModel.requestActivate(task)
        } else if (calling) {
            tasksModel.requestActivate(calling.modelIndex)
        } else if (!windows[0].active) {
            var here = windows.find(function(w) { return w.onCurrentDesktop })
            tasksModel.requestActivate((here || windows[0]).modelIndex)
        } else if (windows.length === 1) {
            tasksModel.requestToggleMinimized(task)
        } else {
            windowsDialog.visualParent = item
            windowsView.load(windows)
            windowsDialog.visible = true
            windowsDialog.requestActivate()
        }
    }

    fullRepresentation: Item {
        id: tasksContainer
        Layout.fillWidth: true
        Layout.minimumWidth: taskRow.implicitWidth
        Layout.minimumHeight: 44
        Layout.preferredHeight: 44

        Component.onCompleted: Qt.callLater(sortPinnedFirst)

        // The whole shelf, beyond this widget: its outermost ancestor smaller than the panel window
        function shelfItem() {
            var item = tasksContainer
            while (item.parent && item.parent.width < tasksContainer.Window.width) item = item.parent
            return item
        }

        // Drawn by this widget over the whole shelf, never reparented into Plasma's items: after a resume,
        // such an item may keep a dangling window, and showing a child in it crashed plasmashell
        Rectangle {
            id: signalOutline
            z: 1000
            visible: root.signaledAppInFront
            onVisibleChanged: if (visible) place()
            function place() {
                if (!tasksContainer.Window.window) return
                const shelf = tasksContainer.shelfItem()
                const corner = shelf.mapToItem(tasksContainer, 0, 0)
                x = corner.x
                y = corner.y
                width = shelf.width
                height = shelf.height
            }
            Connections {
                target: tasksContainer
                function onWidthChanged() { if (signalOutline.visible) signalOutline.place() }
                function onXChanged() { if (signalOutline.visible) signalOutline.place() }
                function onHeightChanged() { if (signalOutline.visible) signalOutline.place() }
            }
            color: "transparent"
            radius: 16
            border.width: 3
            border.color: "#D93025"
        }

        Connections {
            target: root
            function onSortRequested() { tasksContainer.sortPinnedFirst() }
            function onNewInstanceRequested(position) { tasksContainer.launchAt(position) }
        }

        // Sort key of a visual item: its launcher rank when pinned here, otherwise after every pinned item
        function pinRank(visIndex) {
            var item = visualModel.items.get(visIndex).model
            var url = item.LauncherUrlWithoutIcon || item.LauncherUrl || ""
            if (!root.isPinnedHere(Boolean(item.IsLauncher), url)) return Infinity
            var position = url ? tasksModel.launcherPosition(url) : -1
            return position >= 0 ? position : Number.MAX_VALUE
        }

        // Starts a new instance of the app at a position, for the keyboard shortcuts. Positions of pinned
        // apps come from the launcher list, not from the icons shown: they never move when apps open or close.
        function launchAt(position) {
            var pins = root.pinnedHere()
            var visIndex = -1
            if (position < pins.length) {
                var rank = tasksModel.launcherPosition(pins[position])
                for (var i = 0; i < visualModel.items.count && visIndex < 0; i++) {
                    if (pinRank(i) === rank) visIndex = i
                }
            } else {
                visIndex = pinnedSplitIndex() + position - pins.length
            }
            if (visIndex < 0 || visIndex >= visualModel.items.count) return
            if (!Plasmoid.configuration.newWindowOnNumberShortcut) {
                root.clickTask(taskRepeater.itemAt(visIndex))
                return
            }
            tasksModel.requestNewInstance(tasksModel.index(visualModel.items.get(visIndex).model.index, 0))
        }

        function pinnedSplitIndex() {
            var n = visualModel.items.count
            for (var i = 0; i < n; i++) {
                if (pinRank(i) === Infinity) return i
            }
            return n
        }

        // Stable insertion sort: pinned items in launcher order, then unpinned items in their current order
        function sortPinnedFirst() {
            if (dragState.active) return // would shift the indexes held by the drag; sorted again on release
            for (var i = 1; i < visualModel.items.count; i++) {
                var rank = pinRank(i)
                var target = i
                while (target > 0 && rank < pinRank(target - 1)) target--
                if (target !== i) visualModel.items.move(i, target)
            }
        }

        // Writes the visual order of the pinned items back to the launcher list. Only the slots of the
        // items shown here are permuted: launchers pinned in other activities, and the activities each
        // launcher belongs to, are kept.
        function saveLauncherOrder() {
            var order = []
            for (var i = 0; i < pinnedSplitIndex(); i++) {
                var position = pinRank(i)
                if (position !== Number.MAX_VALUE && order.indexOf(position) === -1) order.push(position)
            }
            var slots = order.slice().sort(function(a, b) { return a - b })
            var current = []
            for (var j = 0; j < tasksModel.launcherList.length; j++) current.push(String(tasksModel.launcherList[j]))
            var updated = current.slice()
            for (var k = 0; k < slots.length; k++) updated[slots[k]] = current[order[k]]
            tasksModel.launcherList = updated
        }

        DelegateModel {
            id: visualModel
            model: tasksModel
            delegate: Item {
                id: taskItem
                required property int index
                required property var model
                readonly property int visIndex: DelegateModel.itemsIndex
                // Source row: differs from visIndex as soon as the items have been reordered
                readonly property int modelRow: index

                readonly property bool isWindow: Boolean(model.IsWindow)
                readonly property bool isActive: Boolean(model.IsActive)
                readonly property bool isLauncher: Boolean(model.IsLauncher)
                readonly property bool isCalling: Boolean(model.IsDemandingAttention) && !isActive
                readonly property var itemUrl: model.LauncherUrlWithoutIcon || model.LauncherUrl || ""
                readonly property bool isPinned: {
                    root.launcherRevision // re-evaluate when the launchers change
                    return root.isPinnedHere(isLauncher, itemUrl)
                }
                onIsPinnedChanged: Qt.callLater(root.sortRequested)
                readonly property int otherVd: isWindow ? root.desktopNumberFor(model.VirtualDesktops, Boolean(model.IsOnAllVirtualDesktops)) : 0

                property alias toolTip: nameToolTip

                Layout.preferredWidth: 42
                Layout.preferredHeight: 44
                opacity: (dragState.active && dragState.fromIndex === taskItem.visIndex) ? 0.3 : 1.0

                PlasmaCore.ToolTipArea {
                    id: nameToolTip
                    anchors.fill: parent
                    location: PlasmaCore.Types.BottomEdge
                    active: !dragState.active && !ctxDialog.visible && !infoDialog.visible && !windowsDialog.visible
                    mainText: model.AppName || model.display || ""
                    textFormat: Text.PlainText
                }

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
                        source: shortcutHelper.resolveTaskIcon(model.decoration, root.taskPid(taskItem.modelRow, model.AppPid || 0), String(taskItem.itemUrl))
                    }
                }

                // A window of this app asks for attention
                Rectangle {
                    anchors.centerIn: iconCircle
                    width: 38
                    height: 38
                    radius: 19
                    visible: taskItem.isCalling
                    color: "transparent"
                    border.width: 2.5
                    border.color: KromishTray.Theme.attention
                }

                // Bottom Status Indicator:
                // 1) Active: long dark pill
                // 2) Open on current desktop: short grey pill
                // 3) Open only on another virtual desktop: compact VD number badge, unless the settings hide it
                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: 0
                    visible: taskItem.isWindow && (taskItem.otherVd === 0 || !Plasmoid.configuration.showDesktopNumber)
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
                    visible: taskItem.isWindow && taskItem.otherVd > 0 && Plasmoid.configuration.showDesktopNumber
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
                    parent: nameToolTip // a sibling above it would hide the hovering from it
                    anchors.fill: parent
                    hoverEnabled: true
                    acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
                    cursorShape: dragging ? Qt.ClosedHandCursor : Qt.PointingHandCursor
                    property real pressX: 0
                    property bool dragging: false
                    property bool listWasOpen: false // the same click closes the list it opened
                    property bool held: false // a finger held still opened the menu: its release does nothing more

                    onPressed: function(mouse) {
                        held = false
                        if (mouse.button === Qt.LeftButton) {
                            // The press itself may already have closed the list, as a click outside of it
                            listWasOpen = windowsDialog.visualParent === taskItem
                                && (windowsDialog.visible || Date.now() - windowsDialog.closedAt < 250)
                            pressX = mouse.x
                            dragging = false
                        }
                    }

                    onPositionChanged: function(mouse) {
                        if (!(pressed && (pressedButtons & Qt.LeftButton))) return
                        if (!dragging && Math.abs(mouse.x - pressX) > 10) {
                            dragging = true
                            dragState.active = true
                            dragState.fromIndex = taskItem.visIndex
                            dragState.fromPinned = taskItem.isPinned
                            dragState.iconSource = shortcutHelper.resolveTaskIcon(model.decoration, root.taskPid(taskItem.modelRow, model.AppPid || 0), String(taskItem.itemUrl))
                            var split = tasksContainer.pinnedSplitIndex()
                            if (taskItem.isPinned) {
                                dragState.minSlot = 0
                                dragState.maxSlot = split
                            } else {
                                dragState.minSlot = split
                                dragState.maxSlot = visualModel.items.count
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

                    // A finger has no right button: held still, it opens the menu
                    onPressAndHold: function(mouse) {
                        if (dragging || mouse.source === Qt.MouseEventNotSynthesized) {
                            mouse.accepted = false // a slow click stays a click
                            return
                        }
                        held = true
                        root.openContextMenu(taskItem, taskItem.modelRow, taskItem.isWindow, taskItem.isPinned, taskItem.itemUrl)
                    }

                    onReleased: function(mouse) {
                        if (held) return
                        if (dragging) {
                            var from = dragState.fromIndex
                            var wasPinned = dragState.fromPinned
                            var slot = dragState.dropSlot
                            var to = slot > from ? slot - 1 : slot
                            var minIdx = dragState.minSlot
                            var maxIdx = Math.max(minIdx, dragState.maxSlot - 1)
                            to = Math.max(minIdx, Math.min(maxIdx, to))
                            dragging = false
                            dragState.active = false
                            Qt.callLater(root.sortRequested)
                            if (from >= 0 && to !== from) {
                                visualModel.items.move(from, to)
                                if (wasPinned) tasksContainer.saveLauncherOrder()
                            }
                            return
                        }
                        if (mouse.button === Qt.LeftButton) {
                            ctxDialog.visible = false
                            if (listWasOpen) windowsDialog.visible = false
                            else root.clickTask(taskItem)
                        }
                    }

                    onCanceled: {
                        dragging = false
                        dragState.active = false
                        Qt.callLater(root.sortRequested)
                    }

                    onClicked: function(mouse) {
                        var idx = tasksModel.index(taskItem.modelRow, 0)
                        if (mouse.button === Qt.RightButton) {
                            root.openContextMenu(taskItem, taskItem.modelRow, taskItem.isWindow, taskItem.isPinned, taskItem.itemUrl)
                        } else if (mouse.button === Qt.MiddleButton) {
                            ctxDialog.visible = false
                            tasksModel.requestNewInstance(idx)
                        }
                    }
                }
            }
        }

        QtObject {
            id: dragState
            property bool active: false
            property int fromIndex: -1
            property bool fromPinned: false
            property int minSlot: 0
            property int maxSlot: 0
            property int dropSlot: 0
            property real ghostX: 0
            property var iconSource: "application-x-executable"
        }

        MouseArea {
            anchors.fill: parent
            z: -1
            onPressed: {
                ctxDialog.visible = false
                windowsDialog.visible = false
            }
        }

        RowLayout {
            id: taskRow
            anchors.centerIn: parent
            spacing: 8

            Repeater {
                id: taskRepeater
                model: visualModel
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
        var roles = TaskManager.AbstractTasksModel
        var modelIdx = tasksModel.index(idx, 0)
        var pid = tasksModel.data(modelIdx, roles.AppPid) || 0
        ctxDialog.taskIndex = tasksModel.makePersistentModelIndex(idx)
        ctxDialog.isWindow = isWin
        ctxDialog.isLauncher = isPinnedFlag
        ctxDialog.launcherUrl = url
        ctxDialog.appName = String(tasksModel.data(modelIdx, roles.AppName) || tasksModel.data(modelIdx, Qt.DisplayRole) || "")
        ctxDialog.genericName = String(tasksModel.data(modelIdx, roles.GenericName) || "")
        ctxDialog.appIcon = shortcutHelper.resolveTaskIcon(tasksModel.data(modelIdx, Qt.DecorationRole), pid, String(url || ""))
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
        backgroundHints: PlasmaCore.Types.NoBackground

        // Persistent: rows may shift while the menu is open
        property var taskIndex
        property bool isWindow: false
        property bool isLauncher: false
        property var launcherUrl: ""
        property string appName: ""
        property string genericName: ""
        property var appIcon: "application-x-executable"

        // The entries never change, only their text and visibility: the dialog asks for its size at any
        // moment, and Qt crashes when a layout is measured while its items are being replaced.
        function labelOf(entry) {
            if (entry === "new") return i18n("New window")
            if (entry === "pin") return isLauncher ? i18n("Unpin from shelf") : i18n("Pin to shelf")
            if (entry === "signal") return root.isSignaled(launcherUrl) ? i18n("Clear highlight") : i18n("Highlight in red")
            return entry === "info" ? i18n("Information") : i18n("Close")
        }

        function iconOf(entry) {
            if (entry === "pin") return isLauncher ? "window-unpin" : "window-pin"
            return { new: "window-new", signal: "flag-red", info: "documentinfo", close: "window-close" }[entry]
        }

        mainItem: Item {
            id: menuContent
            readonly property int entryHeight: 34
            readonly property int bottomGap: 14
            readonly property bool hasHeader: ctxDialog.appName.length > 0
            readonly property int headerHeight: hasHeader ? 52 : 0
            readonly property int visibleCount: (ctxDialog.isWindow ? 1 : 0) + (String(ctxDialog.launcherUrl).length > 0 ? 1 : 0) + 3
            readonly property int cardHeight: 12 + headerHeight + visibleCount * entryHeight + Math.max(0, visibleCount - 1) * 2 + (ctxDialog.isWindow ? 9 : 0)
            implicitWidth: 232
            implicitHeight: cardHeight + bottomGap
            width: implicitWidth
            height: implicitHeight
            Layout.minimumWidth: width
            Layout.maximumWidth: width
            Layout.minimumHeight: height
            Layout.maximumHeight: height

            Rectangle {
                id: menuCard
                width: parent.width
                height: menuContent.cardHeight
                radius: 18
                color: KromishTray.Theme.surface
                border.width: 1
                border.color: Qt.rgba(KromishTray.Theme.text.r, KromishTray.Theme.text.g, KromishTray.Theme.text.b, root.isDark ? 0.14 : 0.10)

                Column {
                    id: menuCol
                    x: 6
                    y: 6
                    width: parent.width - 12
                    spacing: 2

                    // App header merged from Information popup.
                    Item {
                        visible: menuContent.hasHeader
                        width: menuCol.width
                        height: 50

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 6
                            anchors.rightMargin: 6
                            anchors.bottomMargin: 6
                            spacing: 10

                            Rectangle {
                                Layout.preferredWidth: 32
                                Layout.preferredHeight: 32
                                radius: 8
                                color: KromishTray.Theme.field
                                clip: true

                                Kirigami.Icon {
                                    anchors.centerIn: parent
                                    width: 24
                                    height: 24
                                    source: ctxDialog.appIcon
                                }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 0

                                Text {
                                    Layout.fillWidth: true
                                    text: ctxDialog.appName
                                    textFormat: Text.PlainText
                                    font.pixelSize: 13
                                    font.weight: Font.Medium
                                    color: KromishTray.Theme.text
                                    elide: Text.ElideRight
                                }

                                Text {
                                    Layout.fillWidth: true
                                    visible: text !== "" && text !== ctxDialog.appName
                                    text: ctxDialog.genericName
                                    textFormat: Text.PlainText
                                    font.pixelSize: 11
                                    color: KromishTray.Theme.textMuted
                                    elide: Text.ElideRight
                                }
                            }
                        }

                        Rectangle {
                            x: 6
                            anchors.bottom: parent.bottom
                            anchors.bottomMargin: 2
                            width: parent.width - 12
                            height: 1
                            color: KromishTray.Theme.text
                            opacity: 0.12
                        }
                    }

                    Repeater {
                        model: ["new", "pin", "signal", "info", "close"]

                        delegate: Item {
                            id: entryWrap
                            required property string modelData
                            readonly property bool isClose: modelData === "close"
                            readonly property bool isVisible: (modelData !== "close" || ctxDialog.isWindow) && (modelData !== "signal" || String(ctxDialog.launcherUrl).length > 0)
                            readonly property string label: ctxDialog.labelOf(modelData)
                            width: menuCol.width
                            height: isVisible ? (menuContent.entryHeight + (isClose ? 9 : 0)) : 0
                            visible: isVisible

                            // Subtle separator before destructive Close action.
                            Rectangle {
                                visible: entryWrap.isClose
                                x: 8
                                y: 4
                                width: parent.width - 16
                                height: 1
                                color: KromishTray.Theme.text
                                opacity: 0.12
                            }

                            Rectangle {
                                y: entryWrap.isClose ? 9 : 0
                                width: parent.width
                                height: menuContent.entryHeight
                                radius: 12
                                color: rowMouse.containsMouse
                                       ? (entryWrap.isClose
                                          ? Qt.rgba(KromishTray.Theme.danger.r, KromishTray.Theme.danger.g, KromishTray.Theme.danger.b, 0.14)
                                          : KromishTray.Theme.hover)
                                       : "transparent"

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 10
                                    anchors.rightMargin: 10
                                    spacing: 10

                                    Kirigami.Icon {
                                        Layout.preferredWidth: 16
                                        Layout.preferredHeight: 16
                                        source: ctxDialog.iconOf(entryWrap.modelData)
                                        color: entryWrap.isClose && rowMouse.containsMouse ? KromishTray.Theme.danger : KromishTray.Theme.text
                                    }

                                    Text {
                                        Layout.fillWidth: true
                                        text: entryWrap.label
                                        font.pixelSize: 13
                                        color: entryWrap.isClose && rowMouse.containsMouse ? KromishTray.Theme.danger : KromishTray.Theme.text
                                    }
                                }

                                MouseArea {
                                    id: rowMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        ctxDialog.visible = false
                                        var idx = ctxDialog.taskIndex
                                        if (entryWrap.modelData === "new") {
                                            tasksModel.requestNewInstance(idx)
                                        } else if (entryWrap.modelData === "pin") {
                                            root.setPinned(ctxDialog.launcherUrl, !ctxDialog.isLauncher)
                                        } else if (entryWrap.modelData === "signal") {
                                            root.toggleSignaled(ctxDialog.launcherUrl)
                                        } else if (entryWrap.modelData === "info") {
                                            root.openTaskInfo(ctxDialog.visualParent, idx, ctxDialog.isLauncher)
                                        } else if (entryWrap.modelData === "close") {
                                            tasksModel.requestClose(idx)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    function openTaskInfo(targetItem, modelIndex, pinned) {
        infoDialog.visualParent = targetItem
        infoView.load(modelIndex, pinned, windowsOf(modelIndex.row))
        infoOpenTimer.restart()
    }

    // Same deferral as the context menu: one popup must be gone before the next one grabs the input
    Timer {
        id: infoOpenTimer
        interval: 40
        onTriggered: {
            infoDialog.visible = true
            infoDialog.requestActivate()
        }
    }

    PlasmaCore.Dialog {
        id: windowsDialog
        property double closedAt: 0
        onVisibleChanged: if (!visible) closedAt = Date.now()
        type: PlasmaCore.Dialog.PopupMenu
        flags: Qt.Popup
        hideOnWindowDeactivate: true
        location: PlasmaCore.Types.BottomEdge
        backgroundHints: PlasmaCore.Types.NoBackground

        mainItem: Item {
            readonly property int bottomGap: 14
            implicitWidth: windowsView.width + 12
            implicitHeight: windowsView.height + 12 + bottomGap
            width: implicitWidth
            height: implicitHeight
            Layout.minimumWidth: width
            Layout.maximumWidth: width
            Layout.minimumHeight: height
            Layout.maximumHeight: height

            Rectangle {
                width: parent.width
                height: windowsView.height + 12
                radius: 18
                color: KromishTray.Theme.surface
                border.width: 1
                border.color: Qt.rgba(KromishTray.Theme.text.r, KromishTray.Theme.text.g, KromishTray.Theme.text.b, root.isDark ? 0.14 : 0.10)

                TaskWindowsView {
                    id: windowsView
                    x: 6
                    y: 6
                    onChosen: function(modelIndex) {
                        windowsDialog.visible = false
                        tasksModel.requestActivate(modelIndex)
                    }
                    onDismissed: windowsDialog.visible = false
                }
            }
        }
    }

    PlasmaCore.Dialog {
        id: infoDialog
        type: PlasmaCore.Dialog.PopupMenu
        flags: Qt.Popup
        hideOnWindowDeactivate: true
        location: PlasmaCore.Types.BottomEdge
        backgroundHints: PlasmaCore.Types.NoBackground

        // A plain item around the layout, for the reason given in ctxDialog
        mainItem: Item {
            readonly property int bottomGap: 14
            implicitWidth: infoView.width
            implicitHeight: infoView.implicitHeight + bottomGap
            width: implicitWidth
            height: implicitHeight
            Layout.minimumWidth: width
            Layout.maximumWidth: width
            Layout.minimumHeight: height
            Layout.maximumHeight: height

            Rectangle {
                width: parent.width
                height: infoView.implicitHeight
                radius: 20
                color: KromishTray.Theme.surface
                border.width: 1
                border.color: Qt.rgba(KromishTray.Theme.text.r, KromishTray.Theme.text.g, KromishTray.Theme.text.b, root.isDark ? 0.14 : 0.10)

                TaskInfoView {
                    id: infoView
                    tasksModel: tasksModel
                    processHelper: shortcutHelper
                    isDark: root.isDark
                    active: infoDialog.visible
                }
            }
        }
    }
}
