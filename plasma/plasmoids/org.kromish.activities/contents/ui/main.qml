pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts

import org.kde.activities as KActivities
import org.kde.kirigami as Kirigami
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.plasmoid
import org.kde.taskmanager as TaskManager

import org.kromish.tray as Kromish

PlasmoidItem {
    id: root

    preferredRepresentation: compactRepresentation

    readonly property bool isDark: Kirigami.Theme.backgroundColor.hslLightness < 0.5
    readonly property bool showActivityName: Boolean(Plasmoid.configuration.showActivityName)
    readonly property bool showDesktopIndicator: Plasmoid.configuration.showDesktopIndicator !== false
    readonly property bool showDesktopName: Plasmoid.configuration.showDesktopName !== false
    readonly property bool showDesktopNumber: Boolean(Plasmoid.configuration.showDesktopNumber)
    readonly property int desktopRows: Number(Plasmoid.configuration.desktopRows || 0)

    Binding { target: Kromish.Theme; property: "isDark"; value: root.isDark }
    Binding { target: Kromish.Theme; property: "accentSoft"; value: trayModel.accentColor }
    Binding { target: Kromish.Theme; property: "accentInk"; value: trayModel.accentTextColor }
    Binding { target: Kromish.Theme; property: "accentStrong"; value: trayModel.accentPrimaryColor }

    Kromish.TrayModel {
        id: trayModel
        Component.onCompleted: enableActivityShortcuts()
        onActivitySwitchPreviousTriggered: root.switchToPreviousActivity()
        onActivitySwitcherOpenTriggered: root.expanded = !root.expanded
    }

    KActivities.ActivityModel {
        id: activityModel
    }

    property string previousActivityId: ""
    property string lastCurrentActivityId: ""

    TaskManager.ActivityInfo {
        id: taskActivityInfo
        onCurrentActivityChanged: {
            var cur = taskActivityInfo.currentActivity
            if (root.lastCurrentActivityId && root.lastCurrentActivityId !== cur) {
                root.previousActivityId = root.lastCurrentActivityId
            }
            if (cur) root.lastCurrentActivityId = cur
        }
        Component.onCompleted: {
            if (taskActivityInfo.currentActivity) {
                root.lastCurrentActivityId = taskActivityInfo.currentActivity
            }
        }
    }

    TaskManager.VirtualDesktopInfo {
        id: virtualDesktopInfo
    }

    readonly property int desktopCount: Math.max(1, virtualDesktopInfo.numberOfDesktops)
    readonly property int currentDesktopIndex: {
        var ids = virtualDesktopInfo.desktopIds || []
        var cur = virtualDesktopInfo.currentDesktop
        for (var i = 0; i < ids.length; i++) {
            if (String(ids[i]) === String(cur)) return i
        }
        return 0
    }
    readonly property string currentDesktopName: {
        var names = virtualDesktopInfo.desktopNames || []
        var n = names[root.currentDesktopIndex]
        return n ? String(n) : i18n("Desktop %1", root.currentDesktopIndex + 1)
    }
    readonly property string desktopLabel: {
        var parts = []
        if (root.showDesktopName) parts.push(root.currentDesktopName)
        if (root.showDesktopNumber) parts.push(String(root.currentDesktopIndex + 1))
        return parts.join(" · ")
    }
    readonly property int effectiveDesktopRows: {
        var raw = root.desktopRows > 0 ? root.desktopRows : Math.max(1, virtualDesktopInfo.desktopLayoutRows)
        return Math.min(3, Math.max(1, Math.min(raw, root.desktopCount)))
    }
    readonly property int desktopCols: Math.ceil(root.desktopCount / root.effectiveDesktopRows)

    readonly property string currentActivityName: taskActivityInfo.activityName(taskActivityInfo.currentActivity) || i18n("Activities")
    readonly property string currentActivityIcon: taskActivityInfo.activityIcon(taskActivityInfo.currentActivity) || "activities"

    function cycleActivity(steps) {
        var list = taskActivityInfo.runningActivities()
        if (!list || list.length <= 1) return
        var cur = taskActivityInfo.currentActivity
        var idx = -1
        for (var i = 0; i < list.length; i++) {
            if (String(list[i]) === cur) { idx = i; break }
        }
        if (idx === -1) idx = 0
        var delta = steps > 0 ? -1 : 1
        var next = (idx + delta + list.length) % list.length
        activityModel.setCurrentActivity(String(list[next]), function() {})
    }

    function switchToPreviousActivity() {
        var list = taskActivityInfo.runningActivities()
        if (!list || list.length <= 1) return
        var prev = root.previousActivityId
        if (prev && prev !== taskActivityInfo.currentActivity) {
            for (var i = 0; i < list.length; i++) {
                if (String(list[i]) === prev) {
                    activityModel.setCurrentActivity(prev, function() {})
                    return
                }
            }
        }
        cycleActivity(-1)
    }

    toolTipMainText: i18n("Activity: %1", root.currentActivityName)
    toolTipSubText: i18n("Meta+A: previous · Meta+Q: switcher · Wheel: change")

    compactRepresentation: Item {
        id: compactRoot
        implicitWidth: pillRect.implicitWidth
        implicitHeight: 36
        Layout.fillWidth: false
        Layout.minimumWidth: implicitWidth
        Layout.preferredWidth: implicitWidth
        Layout.maximumWidth: implicitWidth
        Layout.minimumHeight: 36

        // A click elsewhere on the shelf closes the switcher, as for the other popups
        Kromish.PanelClickWatcher {
            target: compactRoot
            active: root.expanded
            onClickedOutside: root.expanded = false
        }

        Rectangle {
            id: pillRect
            anchors.verticalCenter: parent.verticalCenter
            implicitWidth: (root.showActivityName || root.showDesktopIndicator) ? (pillRow.implicitWidth + 18) : 34
            height: 32
            radius: 16
            color: root.expanded
                   ? Kromish.Theme.accent
                   : (pillMouse.containsMouse ? Kromish.Theme.pillHover : Kromish.Theme.pill)

            Behavior on color { ColorAnimation { duration: 130 } }

            RowLayout {
                id: pillRow
                anchors.centerIn: parent
                spacing: 6

                Kirigami.Icon {
                    Layout.preferredWidth: 16
                    Layout.preferredHeight: 16
                    source: root.currentActivityIcon
                    isMask: root.currentActivityIcon === "activities"
                    color: root.expanded ? Kromish.Theme.accentText : Kromish.Theme.text
                }

                Text {
                    visible: root.showActivityName
                    text: root.currentActivityName
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    Layout.maximumWidth: 110
                    font.pixelSize: 12
                    font.weight: Font.Medium
                    color: root.expanded ? Kromish.Theme.accentText : Kromish.Theme.text
                }

                // Separator between activity and virtual desktop halves.
                Rectangle {
                    visible: root.showDesktopIndicator
                    Layout.preferredWidth: 1
                    Layout.preferredHeight: 16
                    Layout.leftMargin: 3
                    Layout.rightMargin: 3
                    color: root.expanded ? Kromish.Theme.accentText : Kromish.Theme.text
                    opacity: root.expanded ? 0.35 : 0.25
                }

                // Virtual desktop indicator grid (1, 2, or 3 rows).
                Grid {
                    visible: root.showDesktopIndicator
                    columns: root.desktopCols
                    rows: root.effectiveDesktopRows
                    rowSpacing: root.effectiveDesktopRows === 1 ? 0 : 2
                    columnSpacing: root.effectiveDesktopRows === 1 ? 3 : 2
                    Layout.alignment: Qt.AlignVCenter

                    Repeater {
                        model: root.desktopCount

                        delegate: Rectangle {
                            required property int index
                            readonly property bool isCurrent: index === root.currentDesktopIndex
                            width: root.effectiveDesktopRows === 1
                                   ? (isCurrent ? 14 : 6)
                                   : (root.effectiveDesktopRows === 2 ? 9 : 8)
                            height: root.effectiveDesktopRows === 1
                                    ? 6
                                    : (root.effectiveDesktopRows === 2 ? 6 : 4)
                            radius: root.effectiveDesktopRows === 1 ? 3 : (root.effectiveDesktopRows === 2 ? 2 : 1.5)
                            color: isCurrent
                                   ? (root.expanded ? Kromish.Theme.accentText : Kromish.Theme.primary)
                                   : (root.expanded ? Qt.rgba(Kromish.Theme.accentText.r, Kromish.Theme.accentText.g, Kromish.Theme.accentText.b, 0.30) : Kromish.Theme.inactive)

                            Behavior on color { ColorAnimation { duration: 140 } }
                            Behavior on width { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                        }
                    }
                }

                Text {
                    visible: root.showDesktopIndicator && root.desktopLabel.length > 0
                    text: root.desktopLabel
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    Layout.maximumWidth: 110
                    Layout.leftMargin: 1
                    font.pixelSize: 12
                    font.weight: Font.Medium
                    color: root.expanded ? Kromish.Theme.accentText : Kromish.Theme.text
                }
            }

            MouseArea {
                id: pillMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.expanded = !root.expanded
                onWheel: function(wheel) {
                    if (wheel.angleDelta.y !== 0) {
                        root.cycleActivity(wheel.angleDelta.y > 0 ? 1 : -1)
                    }
                }
            }
        }
    }

    fullRepresentation: Item {
        id: popupRoot
        implicitWidth: 376
        implicitHeight: activitiesView.desiredHeight
        Layout.minimumWidth: 340
        Layout.preferredWidth: 376
        Layout.minimumHeight: implicitHeight
        Layout.maximumHeight: implicitHeight
        Layout.preferredHeight: implicitHeight

        ActivitiesView {
            id: activitiesView
            anchors.fill: parent
            anchors.margins: 14
            shown: root.expanded
            activityModel: activityModel
            currentActivityId: taskActivityInfo.currentActivity
            showActivityName: root.showActivityName
            onCloseRequested: root.expanded = false
            onToggleShowNameRequested: Plasmoid.configuration.showActivityName = !root.showActivityName
        }
    }
}
