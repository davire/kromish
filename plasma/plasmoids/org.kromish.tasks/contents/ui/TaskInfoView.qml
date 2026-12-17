pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts

import org.kde.kirigami as Kirigami
import org.kde.taskmanager as TaskManager

// Details of one task: its windows, and the resources used by its process tree.
ColumnLayout {
    id: infoRoot

    required property var tasksModel
    required property var processHelper // org.kromish.tray TrayModel, for processInfo()
    required property bool isDark
    required property bool active // refreshes only while shown
    required property var desktopNames
    required property var desktopIds

    property string appName: ""
    property string genericName: ""
    property var appIcon: "application-x-executable"
    property string launcherUrl: ""
    property bool pinned: false
    property int pid: 0
    property var windows: [] // [{ title, desktop }]
    property var process: ({})
    property real cpuPercent: -1 // -1 until two samples are available
    property var lastSample: null

    readonly property int maxWindows: 6
    readonly property color textColor: isDark ? "#E3E3E3" : "#1F1F1F"
    readonly property color mutedColor: isDark ? "#9AA0A6" : "#5F6368"
    readonly property bool running: pid > 0 && process.processCount !== undefined

    readonly property var details: {
        var rows = []
        if (running) {
            rows.push({ label: "Processeur", value: cpuPercent < 0 ? "Mesure…" : cpuPercent.toLocaleString(Qt.locale(), "f", 1) + " %" })
            rows.push({ label: "Mémoire", value: formatMemory(process.memoryKiB) })
            rows.push({ label: "Ouverte depuis", value: formatDuration(process.elapsedSeconds) })
            rows.push({ label: "Processus", value: "PID " + pid + (process.processCount > 1 ? "  (" + process.processCount + " au total)" : "") })
        } else if (windows.length === 0) {
            rows.push({ label: "État", value: "Non lancée" })
        }
        rows.push({ label: "Étagère", value: pinned ? "Épinglée" : "Non épinglée" })
        if (process.executable || process.command) rows.push({ label: "Programme", value: process.executable || process.command })
        if (launcherUrl) rows.push({ label: "Lanceur", value: launcherUrl.replace(/^applications:/, "").replace(/^file:\/\//, "") })
        return rows
    }

    width: 320
    spacing: 10
    // The dialog follows these hints; without them it keeps the height of the previously shown task
    Layout.minimumWidth: 320
    Layout.maximumWidth: 320
    Layout.minimumHeight: implicitHeight
    Layout.maximumHeight: implicitHeight

    function formatMemory(kib) {
        var mib = kib / 1024
        return mib >= 1024 ? (mib / 1024).toLocaleString(Qt.locale(), "f", 1) + " Gio" : Math.round(mib) + " Mio"
    }

    function formatDuration(seconds) {
        var minutes = Math.floor(seconds / 60)
        if (minutes < 1) return "moins d'une minute"
        if (minutes < 60) return minutes + " min"
        var hours = Math.floor(minutes / 60)
        if (hours < 24) return hours + " h " + String(minutes % 60).padStart(2, "0")
        return Math.floor(hours / 24) + " j " + (hours % 24) + " h"
    }

    function desktopLabel(index) {
        var roles = TaskManager.AbstractTasksModel
        if (tasksModel.data(index, roles.IsOnAllVirtualDesktops)) return "Tous les bureaux"
        var ids = tasksModel.data(index, roles.VirtualDesktops) || []
        for (var i = 0; i < desktopIds.length; i++) {
            if (ids.length > 0 && desktopIds[i] === ids[0]) return desktopNames[i] || ("Bureau " + (i + 1))
        }
        return ""
    }

    function load(index, isPinned) {
        var roles = TaskManager.AbstractTasksModel
        appName = tasksModel.data(index, roles.AppName) || tasksModel.data(index, Qt.DisplayRole) || "Application"
        genericName = tasksModel.data(index, roles.GenericName) || ""
        appIcon = tasksModel.data(index, Qt.DecorationRole) || "application-x-executable"
        launcherUrl = String(tasksModel.data(index, roles.LauncherUrlWithoutIcon) || "")
        pinned = isPinned
        pid = tasksModel.data(index, roles.AppPid) || 0

        var list = []
        var children = tasksModel.rowCount(index)
        for (var i = 0; i < children; i++) {
            var child = tasksModel.index(i, 0, index)
            list.push({ title: tasksModel.data(child, Qt.DisplayRole) || "", desktop: desktopLabel(child) })
        }
        if (children === 0 && tasksModel.data(index, roles.IsWindow)) {
            list.push({ title: tasksModel.data(index, Qt.DisplayRole) || "", desktop: desktopLabel(index) })
        }
        windows = list

        cpuPercent = -1
        lastSample = null
        sample()
    }

    function sample() {
        var info = pid > 0 ? processHelper.processInfo(pid) : {}
        var now = Date.now()
        if (lastSample && info.cpuSeconds !== undefined) {
            // Share of the whole machine, like the system monitor. Negative when a child process has just exited.
            var load = (info.cpuSeconds - lastSample.cpuSeconds) / ((now - lastSample.time) / 1000) / info.cpuCount * 100
            cpuPercent = Math.max(0, load)
        }
        lastSample = info.cpuSeconds !== undefined ? { cpuSeconds: info.cpuSeconds, time: now } : null
        process = info
    }

    Timer {
        interval: 1500
        repeat: true
        running: infoRoot.active && infoRoot.pid > 0
        onTriggered: infoRoot.sample()
    }

    RowLayout {
        Layout.fillWidth: true
        Layout.margins: 6
        Layout.bottomMargin: 0
        spacing: 12

        Kirigami.Icon {
            Layout.preferredWidth: 36
            Layout.preferredHeight: 36
            source: infoRoot.appIcon
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 1

            Text {
                Layout.fillWidth: true
                text: infoRoot.appName
                textFormat: Text.PlainText
                font.pixelSize: 15
                font.weight: Font.Medium
                color: infoRoot.textColor
                elide: Text.ElideRight
            }

            Text {
                Layout.fillWidth: true
                visible: text !== "" && text !== infoRoot.appName
                text: infoRoot.genericName
                textFormat: Text.PlainText
                font.pixelSize: 12
                color: infoRoot.mutedColor
                elide: Text.ElideRight
            }
        }
    }

    // Open windows
    Rectangle {
        Layout.fillWidth: true
        Layout.preferredHeight: windowColumn.implicitHeight + 20
        visible: infoRoot.windows.length > 0
        radius: 14
        color: infoRoot.isDark ? "#282A2E" : "#F8FAFD"

        ColumnLayout {
            id: windowColumn
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 10
            spacing: 6

            Text {
                text: infoRoot.windows.length > 1 ? infoRoot.windows.length + " fenêtres" : "1 fenêtre"
                font.pixelSize: 12
                font.weight: Font.Medium
                color: infoRoot.mutedColor
            }

            Repeater {
                model: infoRoot.windows.slice(0, infoRoot.maxWindows)

                delegate: RowLayout {
                    id: windowRow
                    required property var modelData
                    Layout.fillWidth: true
                    spacing: 8

                    Text {
                        Layout.fillWidth: true
                        text: windowRow.modelData.title
                        textFormat: Text.PlainText
                        font.pixelSize: 12
                        color: infoRoot.textColor
                        elide: Text.ElideRight
                    }

                    Text {
                        visible: text !== ""
                        text: windowRow.modelData.desktop
                        textFormat: Text.PlainText
                        font.pixelSize: 11
                        color: infoRoot.mutedColor
                    }
                }
            }

            Text {
                visible: infoRoot.windows.length > infoRoot.maxWindows
                text: "+ " + (infoRoot.windows.length - infoRoot.maxWindows) + " autres"
                font.pixelSize: 11
                color: infoRoot.mutedColor
            }
        }
    }

    GridLayout {
        Layout.fillWidth: true
        Layout.margins: 6
        Layout.topMargin: 0
        columns: 2
        columnSpacing: 14
        rowSpacing: 6

        Repeater {
            // Alternates label and value cells
            model: infoRoot.details.length * 2

            delegate: Text {
                required property int index
                readonly property bool isLabel: index % 2 === 0
                readonly property var entry: infoRoot.details[Math.floor(index / 2)] || { label: "", value: "" }

                Layout.fillWidth: !isLabel
                text: isLabel ? entry.label : entry.value
                textFormat: Text.PlainText
                font.pixelSize: 12
                color: isLabel ? infoRoot.mutedColor : infoRoot.textColor
                elide: Text.ElideMiddle
            }
        }
    }
}
