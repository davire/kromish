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
    toolTipSubText: i18n("Alt+A: previous · Alt+Q: switcher · Wheel: change")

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
            implicitWidth: root.showActivityName ? (pillRow.implicitWidth + 18) : 34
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
                    elide: Text.ElideRight
                    Layout.maximumWidth: 110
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
