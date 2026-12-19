pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts

import org.kde.kirigami as Kirigami
import org.kde.taskmanager as TaskManager

import org.kromish.tray as Kromish

// Details of one task: header, live CPU sparkline + memory, open windows, and process metadata.
Item {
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
    property var cpuHistory: [] // last maxSamples values in [0, 100]

    readonly property int maxWindows: 6
    readonly property int maxSamples: 20
    readonly property bool running: pid > 0 && process.processCount !== undefined

    readonly property var details: {
        var rows = []
        if (running) {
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

    readonly property int shownWindows: Math.min(windows.length, maxWindows)
    readonly property bool hasSubtitle: genericName !== "" && genericName !== appName
    readonly property int headerHeight: hasSubtitle ? (genericName.length > 32 ? 60 : 44) : 42
    readonly property int perfCardHeight: running ? (20 + 38 + 8 + 36) : 0 // padding + labels/values + gap + sparkline
    readonly property int windowsCardHeight: windows.length > 0 ? (20 + 16 + shownWindows * 24 + (windows.length > maxWindows ? 18 : 0)) : 0
    readonly property int detailsHeight: details.length > 0 ? (details.length * 18 + (details.length - 1) * 6) : 0
    readonly property int sectionCount: 1 + (running ? 1 : 0) + (windows.length > 0 ? 1 : 0) + (details.length > 0 ? 1 : 0)

    width: 344
    implicitWidth: 344
    implicitHeight: 28 + headerHeight + perfCardHeight + windowsCardHeight + detailsHeight + (sectionCount - 1) * 10
    height: implicitHeight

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
        cpuHistory = []
        sample()
    }

    function sample() {
        var info = pid > 0 ? processHelper.processInfo(pid) : {}
        var now = Date.now()
        if (lastSample && info.cpuSeconds !== undefined) {
            // Share of the whole machine, like the system monitor. Negative when a child process has just exited.
            var load = (info.cpuSeconds - lastSample.cpuSeconds) / ((now - lastSample.time) / 1000) / info.cpuCount * 100
            cpuPercent = Math.max(0, Math.min(100, load))
            var next = cpuHistory.slice(-(maxSamples - 1))
            next.push(cpuPercent)
            cpuHistory = next
            cpuGraph.requestPaint()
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

    Column {
        id: contentCol
        x: 12
        y: 12
        width: infoRoot.width - 24
        spacing: 10

        // Header
        RowLayout {
            width: parent.width
            height: Math.max(42, infoRoot.headerHeight)
            spacing: 12

            Rectangle {
                Layout.preferredWidth: 42
                Layout.preferredHeight: 42
                radius: 10
                color: Kromish.Theme.field
                clip: true

                Kirigami.Icon {
                    anchors.centerIn: parent
                    width: 32
                    height: 32
                    source: infoRoot.appIcon
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2

                Text {
                    Layout.fillWidth: true
                    text: infoRoot.appName
                    textFormat: Text.PlainText
                    font.pixelSize: 15
                    font.weight: Font.Medium
                    color: Kromish.Theme.text
                    elide: Text.ElideRight
                }

                Text {
                    Layout.fillWidth: true
                    visible: text !== "" && text !== infoRoot.appName
                    text: infoRoot.genericName
                    textFormat: Text.PlainText
                    font.pixelSize: 12
                    color: Kromish.Theme.textMuted
                    wrapMode: Text.WordWrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                }
            }
        }

        // Live CPU & Memory card with sparkline graph
        Rectangle {
            width: parent.width
            height: infoRoot.perfCardHeight
            visible: infoRoot.running
            radius: 14
            color: Kromish.Theme.card

            Column {
                id: perfCol
                x: 12
                y: 10
                width: parent.width - 24
                spacing: 8

                RowLayout {
                    width: parent.width
                    spacing: 12

                    Column {
                        Layout.fillWidth: true
                        spacing: 1

                        Text {
                            text: i18n("CPU")
                            font.pixelSize: 11
                            font.weight: Font.Medium
                            color: Kromish.Theme.textMuted
                        }

                        Text {
                            text: infoRoot.cpuPercent < 0
                                  ? i18n("Measuring…")
                                  : infoRoot.cpuPercent.toLocaleString(Qt.locale(), "f", 1) + " %"
                            font.pixelSize: 15
                            font.weight: Font.Medium
                            color: Kromish.Theme.text
                        }
                    }

                    Column {
                        Layout.alignment: Qt.AlignRight
                        spacing: 1

                        Text {
                            anchors.right: parent.right
                            text: i18n("Memory")
                            font.pixelSize: 11
                            font.weight: Font.Medium
                            color: Kromish.Theme.textMuted
                        }

                        Text {
                            anchors.right: parent.right
                            text: infoRoot.formatMemory(infoRoot.process.memoryKiB || 0)
                            font.pixelSize: 15
                            font.weight: Font.Medium
                            color: Kromish.Theme.text
                        }
                    }
                }

                Canvas {
                    id: cpuGraph
                    width: parent.width
                    height: 36
                    readonly property color lineColor: Kromish.Theme.primary
                    readonly property color gridColor: Qt.rgba(Kromish.Theme.text.r, Kromish.Theme.text.g, Kromish.Theme.text.b, 0.09)
                    onLineColorChanged: requestPaint()
                    onPaint: {
                        var ctx = getContext("2d")
                        ctx.reset()
                        var w = width
                        var h = height

                        // Subtle baseline & mid-line
                        ctx.strokeStyle = gridColor
                        ctx.lineWidth = 1
                        ctx.beginPath()
                        ctx.moveTo(0, h - 1)
                        ctx.lineTo(w, h - 1)
                        ctx.moveTo(0, h / 2)
                        ctx.lineTo(w, h / 2)
                        ctx.stroke()

                        var pts = infoRoot.cpuHistory
                        if (!pts || pts.length < 2) return

                        // Auto-scale ceiling so low-CPU apps still show a readable curve (min 10%)
                        var peak = 10
                        for (var i = 0; i < pts.length; i++) {
                            if (pts[i] > peak) peak = pts[i]
                        }
                        var ceil = Math.min(100, peak * 1.25)
                        var step = w / (infoRoot.maxSamples - 1)
                        var startX = w - (pts.length - 1) * step

                        // Translucent area fill
                        ctx.beginPath()
                        ctx.moveTo(startX, h - 1)
                        for (var j = 0; j < pts.length; j++) {
                            var x = startX + j * step
                            var y = (h - 2) - (pts[j] / ceil) * (h - 5)
                            ctx.lineTo(x, y)
                        }
                        ctx.lineTo(w, h - 1)
                        ctx.closePath()
                        ctx.fillStyle = Qt.rgba(lineColor.r, lineColor.g, lineColor.b, 0.16)
                        ctx.fill()

                        // Sparkline stroke
                        ctx.beginPath()
                        for (var k = 0; k < pts.length; k++) {
                            var lx = startX + k * step
                            var ly = (h - 2) - (pts[k] / ceil) * (h - 5)
                            if (k === 0) ctx.moveTo(lx, ly)
                            else ctx.lineTo(lx, ly)
                        }
                        ctx.strokeStyle = lineColor
                        ctx.lineWidth = 1.75
                        ctx.lineJoin = "round"
                        ctx.lineCap = "round"
                        ctx.stroke()
                    }
                }
            }
        }

        // Open windows
        Rectangle {
            width: parent.width
            height: infoRoot.windowsCardHeight
            visible: infoRoot.windows.length > 0
            radius: 14
            color: Kromish.Theme.card

            Column {
                id: windowColumn
                x: 12
                y: 10
                width: parent.width - 24
                spacing: 6

                Text {
                    text: infoRoot.windows.length > 1 ? i18n("%1 windows", infoRoot.windows.length) : i18n("1 window")
                    font.pixelSize: 11
                    font.weight: Font.Medium
                    color: Kromish.Theme.textMuted
                }

                Repeater {
                    model: infoRoot.windows.slice(0, infoRoot.maxWindows)

                    delegate: RowLayout {
                        id: windowRow
                        required property var modelData
                        width: windowColumn.width
                        spacing: 8

                        Text {
                            Layout.fillWidth: true
                            text: windowRow.modelData.title
                            textFormat: Text.PlainText
                            font.pixelSize: 12
                            color: Kromish.Theme.text
                            elide: Text.ElideRight
                        }

                        Rectangle {
                            visible: Boolean(windowRow.modelData.desktop)
                            Layout.preferredHeight: 20
                            Layout.preferredWidth: vdText.implicitWidth + 12
                            radius: 10
                            color: Kromish.Theme.pill

                            Text {
                                id: vdText
                                anchors.centerIn: parent
                                text: windowRow.modelData.desktop
                                textFormat: Text.PlainText
                                font.pixelSize: 11
                                font.weight: Font.Medium
                                color: Kromish.Theme.textSecondary
                            }
                        }
                    }
                }

                Text {
                    visible: infoRoot.windows.length > infoRoot.maxWindows
                    text: "+ " + (infoRoot.windows.length - infoRoot.maxWindows)
                    font.pixelSize: 11
                    color: Kromish.Theme.textMuted
                }
            }
        }

        // Process & metadata details
        Column {
            width: parent.width
            spacing: 6
            leftPadding: 4
            rightPadding: 4

            Repeater {
                model: infoRoot.details

                delegate: RowLayout {
                    required property var modelData
                    width: contentCol.width - 8
                    spacing: 12

                    Text {
                        Layout.preferredWidth: 82
                        text: modelData.label
                        textFormat: Text.PlainText
                        font.pixelSize: 12
                        color: Kromish.Theme.textMuted
                    }

                    Text {
                        Layout.fillWidth: true
                        text: modelData.value
                        textFormat: Text.PlainText
                        font.pixelSize: 12
                        color: Kromish.Theme.text
                        elide: Text.ElideMiddle
                    }
                }
            }
        }
    }
}
