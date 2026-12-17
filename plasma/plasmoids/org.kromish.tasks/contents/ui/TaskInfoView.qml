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
            rows.push({ label: i18n("CPU"), value: cpuPercent < 0 ? i18n("Measuring…") : cpuPercent.toLocaleString(Qt.locale(), "f", 1) + " %" })
            rows.push({ label: i18n("Memory"), value: formatMemory(process.memoryKiB) })
            rows.push({ label: i18n("Running for"), value: formatDuration(process.elapsedSeconds) })
            rows.push({ label: i18n("Process"), value: "PID " + pid + (process.processCount > 1 ? i18n("  (%1 total)", process.processCount) : "") })
        } else if (windows.length === 0) {
            rows.push({ label: i18n("State"), value: i18n("Not running") })
        }
        rows.push({ label: i18n("Shelf"), value: pinned ? i18n("Pinned") : i18n("Unpinned") })
        if (process.executable || process.command) rows.push({ label: i18n("Command"), value: process.executable || process.command })
        if (launcherUrl) rows.push({ label: i18n("Launcher"), value: launcherUrl.replace(/^applications:/, "").replace(/^file:\/\//, "") })
        return rows
    }

    width: 320
    spacing: 10

    function formatMemory(kib) {
        var mib = kib / 1024
        return mib >= 1024 ? (mib / 1024).toLocaleString(Qt.locale(), "f", 1) + " GiB" : Math.round(mib) + " MiB"
    }

    function formatDuration(seconds) {
        var minutes = Math.floor(seconds / 60)
        if (minutes < 1) return i18n("less than a minute")
        if (minutes < 60) return i18n("%1 min", minutes)
        var hours = Math.floor(minutes / 60)
        if (hours < 24) return i18n("%1 h %2", hours, String(minutes % 60).padStart(2, "0"))
        return i18n("%1 d %2 h", Math.floor(hours / 24), hours % 24)
    }

    // windowList: as returned by windowsOf() in main.qml
    function load(index, isPinned, windowList) {
        var roles = TaskManager.AbstractTasksModel
        appName = tasksModel.data(index, roles.AppName) || tasksModel.data(index, Qt.DisplayRole) || "Application"
        genericName = tasksModel.data(index, roles.GenericName) || ""
        pid = tasksModel.data(index, roles.AppPid) || 0
        launcherUrl = String(tasksModel.data(index, roles.LauncherUrlWithoutIcon) || "")
        appIcon = processHelper.resolveTaskIcon(tasksModel.data(index, Qt.DecorationRole), pid, launcherUrl)
        pinned = isPinned

        windows = windowList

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
                text: infoRoot.windows.length > 1 ? i18n("%1 windows", infoRoot.windows.length) : i18n("1 window")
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
