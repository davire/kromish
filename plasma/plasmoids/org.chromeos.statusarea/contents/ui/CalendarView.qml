pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts

import org.chromeos.tray as ChromeTray
import org.kde.plasma.plasmoid
import org.kde.plasma.workspace.calendar as PlasmaCalendar

Item {
    id: calRoot

    ChromeTray.TrayModel { id: tzHelper }

    PlasmaCalendar.EventPluginsManager {
        id: eventPluginsManager
        Component.onCompleted: populateEnabledPluginsList(["holidaysevents", "astronomicalevents"])
    }

    PlasmaCalendar.Calendar {
        id: calendarBackend
        displayedDate: calRoot.displayDate
        Component.onCompleted: {
            daysModel.setPluginsManager(eventPluginsManager)
            goToYearAndMonth(calRoot.displayDate.getFullYear(), calRoot.displayDate.getMonth() + 1)
            daysModel.update()
        }
    }

    Connections {
        target: calendarBackend.daysModel
        function onAgendaUpdated() {
            calRoot.eventsRevision++
        }
    }

    Connections {
        target: eventPluginsManager
        function onDataReady() {
            calRoot.eventsRevision++
        }
    }

    property date displayDate: new Date()
    property date selectedDate: new Date()
    property date nowDate: new Date()
    property bool editingTimezones: false
    property int eventsRevision: 0

    readonly property var monthNames: [
        "janvier", "février", "mars", "avril", "mai", "juin",
        "juillet", "août", "septembre", "octobre", "novembre", "décembre"
    ]

    readonly property var presetTimeZones: [
        "UTC",
        "Europe/London",
        "America/New_York",
        "America/Los_Angeles",
        "America/Montreal",
        "Asia/Tokyo",
        "Asia/Shanghai",
        "Australia/Sydney"
    ]

    Timer {
        interval: 15000
        running: calRoot.visible
        repeat: true
        onTriggered: calRoot.nowDate = new Date()
    }

    function formatTimeInZone(tz) {
        return tzHelper.formatTimeZone(tz)
    }

    function zoneLabel(tz) {
        var parts = tz.split("/")
        return parts[parts.length - 1].replace(/_/g, " ")
    }

    function getTimeZones() {
        var raw = Plasmoid.configuration.timeZones
        var out = []
        if (raw && raw.length !== undefined) {
            for (var i = 0; i < raw.length; i++) {
                if (raw[i]) out.push(String(raw[i]))
            }
        }
        return out
    }

    function addTimeZone(tz) {
        var clean = tz.trim()
        if (!clean) return
        var list = getTimeZones()
        if (list.indexOf(clean) === -1) {
            list.push(clean)
            Plasmoid.configuration.timeZones = list
        }
    }

    function removeTimeZone(tz) {
        var list = getTimeZones().filter(function(item) {
            return item !== tz
        })
        Plasmoid.configuration.timeZones = list
    }

    function buildMonthDays(year, month) {
        var first = new Date(year, month, 1)
        var startOffset = (first.getDay() + 6) % 7
        var days = []
        var startDate = new Date(year, month, 1 - startOffset)
        var today = new Date()
        for (var i = 0; i < 35; i++) {
            var d = new Date(startDate.getFullYear(), startDate.getMonth(), startDate.getDate() + i)
            days.push({
                day: d.getDate(),
                month: d.getMonth(),
                year: d.getFullYear(),
                inMonth: d.getMonth() === month,
                isToday: d.getFullYear() === today.getFullYear() &&
                         d.getMonth() === today.getMonth() &&
                         d.getDate() === today.getDate()
            })
        }
        return days
    }

    function shiftMonth(delta) {
        displayDate = new Date(displayDate.getFullYear(), displayDate.getMonth() + delta, 1)
        calendarBackend.goToYearAndMonth(displayDate.getFullYear(), displayDate.getMonth() + 1)
        if (calendarBackend.daysModel) calendarBackend.daysModel.update()
    }

    function isSameDay(a, b) {
        return a.getFullYear() === b.getFullYear() &&
               a.getMonth() === b.getMonth() &&
               a.getDate() === b.getDate()
    }

    readonly property var fixedHolidays: ({
        "1-1": "Jour de l'an",
        "5-1": "Fête du Travail",
        "5-8": "Victoire 1945",
        "7-14": "Fête nationale",
        "8-15": "Assomption",
        "11-1": "Toussaint",
        "11-11": "Armistice 1918",
        "12-21": "Solstice d'hiver",
        "12-25": "Noël",
        "12-31": "Réveillon de la Saint-Sylvestre"
    })

    function eventsFor(year, month, day, rev) {
        void rev
        var out = []
        if (calendarBackend.daysModel) {
            var dt = new Date(year, month, day, 12, 0, 0)
            var list = calendarBackend.daysModel.eventsForDate(dt)
            if (list && list.length) {
                for (var i = 0; i < list.length; i++) {
                    out.push(list[i])
                }
            }
        }
        var key = (month + 1) + "-" + day
        if (out.length === 0 && fixedHolidays[key]) {
            out.push({ title: fixedHolidays[key], isAllDay: true, startDateTime: null })
        }
        return out
    }

    function formatSelectedDayTitle() {
        if (isSameDay(selectedDate, nowDate)) return "Aujourd'hui"
        return selectedDate.getDate() + " " + monthNames[selectedDate.getMonth()]
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 10

        // Header: "décembre 2026" + Timezone config + Today icon + ^ v arrows
        RowLayout {
            Layout.fillWidth: true
            spacing: 4

            Text {
                Layout.fillWidth: true
                text: calRoot.monthNames[calRoot.displayDate.getMonth()] + " " + calRoot.displayDate.getFullYear()
                font.pixelSize: 16
                font.weight: Font.Medium
                color: "#1F1F1F"
            }

            Rectangle {
                Layout.preferredWidth: 30; Layout.preferredHeight: 30; radius: 15
                color: tzBtnMouse.containsMouse || calRoot.editingTimezones ? tzHelper.accentColor : "transparent"
                ChromeIcons { anchors.centerIn: parent; name: "settings"; size: 16; color: calRoot.editingTimezones ? tzHelper.accentTextColor : "#444746" }
                MouseArea {
                    id: tzBtnMouse
                    anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    onClicked: calRoot.editingTimezones = !calRoot.editingTimezones
                }
            }

            Rectangle {
                Layout.preferredWidth: 30; Layout.preferredHeight: 30; radius: 15
                color: todayBtnMouse.containsMouse ? "#DCE2E9" : "transparent"
                ChromeIcons { anchors.centerIn: parent; name: "calendar"; size: 17; color: "#444746" }
                MouseArea {
                    id: todayBtnMouse
                    anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        calRoot.editingTimezones = false
                        calRoot.displayDate = new Date()
                    }
                }
            }

            Rectangle {
                Layout.preferredWidth: 30; Layout.preferredHeight: 30; radius: 15
                color: prevMouse.containsMouse ? "#DCE2E9" : "transparent"
                ChromeIcons { anchors.centerIn: parent; name: "up"; size: 15; color: "#444746" }
                MouseArea {
                    id: prevMouse
                    anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    onClicked: calRoot.shiftMonth(-1)
                }
            }

            Rectangle {
                Layout.preferredWidth: 30; Layout.preferredHeight: 30; radius: 15
                color: nextMouse.containsMouse ? "#DCE2E9" : "transparent"
                ChromeIcons { anchors.centerIn: parent; name: "down"; size: 15; color: "#444746" }
                MouseArea {
                    id: nextMouse
                    anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    onClicked: calRoot.shiftMonth(1)
                }
            }
        }

        // Inline Timezone Picker Mode
        ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 8
            visible: calRoot.editingTimezones

            Text {
                text: "Fuseaux horaires enregistrés"
                font.pixelSize: 13
                font.weight: Font.Medium
                color: "#444746"
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 36
                radius: 18
                color: "#FFFFFF"
                border.width: 1
                border.color: "#DDE3EA"

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 12
                    anchors.rightMargin: 8
                    TextInput {
                        id: customTzInput
                        Layout.fillWidth: true
                        font.pixelSize: 13
                        color: "#1F1F1F"
                        verticalAlignment: TextInput.AlignVCenter
                        onAccepted: {
                            calRoot.addTimeZone(text)
                            text = ""
                        }
                        Text {
                            anchors.fill: parent
                            verticalAlignment: Text.AlignVCenter
                            text: "Ajouter (ex: America/New_York)..."
                            font.pixelSize: 12
                            color: "#5F6368"
                            visible: !customTzInput.text && !customTzInput.activeFocus
                        }
                    }
                    Rectangle {
                        Layout.preferredWidth: 26; Layout.preferredHeight: 26; radius: 13
                        color: tzHelper.accentPrimaryColor
                        Text { anchors.centerIn: parent; text: "+"; font.pixelSize: 14; color: "#FFFFFF" }
                        MouseArea {
                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                calRoot.addTimeZone(customTzInput.text)
                                customTzInput.text = ""
                            }
                        }
                    }
                }
            }

            Flow {
                Layout.fillWidth: true
                spacing: 6
                Repeater {
                    model: calRoot.presetTimeZones
                    delegate: Rectangle {
                        required property string modelData
                        readonly property bool added: calRoot.getTimeZones().indexOf(modelData) !== -1
                        width: presetLbl.implicitWidth + 18
                        height: 28
                        radius: 14
                        color: added ? tzHelper.accentColor : "#E6EBF1"
                        Text {
                            id: presetLbl
                            anchors.centerIn: parent
                            text: (added ? "✓ " : "+ ") + calRoot.zoneLabel(modelData)
                            font.pixelSize: 11
                            font.weight: Font.Medium
                            color: added ? tzHelper.accentTextColor : "#1F1F1F"
                        }
                        MouseArea {
                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                            onClicked: added ? calRoot.removeTimeZone(modelData) : calRoot.addTimeZone(modelData)
                        }
                    }
                }
            }

            Item { Layout.fillHeight: true }
        }

        // Normal Calendar Mode
        ColumnLayout {
            id: calNormalCol
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 8
            visible: !calRoot.editingTimezones

            readonly property var selectedEvents: calRoot.eventsFor(
                calRoot.selectedDate.getFullYear(),
                calRoot.selectedDate.getMonth(),
                calRoot.selectedDate.getDate(),
                calRoot.eventsRevision
            )

            // ChromeOS Selected Day Event Card (above calendar)
            Rectangle {
                Layout.fillWidth: true
                visible: calNormalCol.selectedEvents.length > 0
                implicitHeight: eventCardCol.implicitHeight + 16
                radius: 16
                color: "#F8FAFD"
                border.width: 1
                border.color: "#E1E6EC"

                ColumnLayout {
                    id: eventCardCol
                    anchors.fill: parent
                    anchors.margins: 8
                    anchors.leftMargin: 12
                    anchors.rightMargin: 12
                    spacing: 4

                    Text {
                        text: calRoot.formatSelectedDayTitle()
                        font.pixelSize: 11
                        font.weight: Font.Medium
                        color: tzHelper.accentPrimaryColor
                    }

                    Repeater {
                        model: Math.min(3, calNormalCol.selectedEvents.length)
                        delegate: RowLayout {
                            required property int index
                            readonly property var ev: calNormalCol.selectedEvents[index]
                            Layout.fillWidth: true
                            spacing: 8

                            Rectangle {
                                width: 8
                                height: 8
                                radius: 4
                                color: tzHelper.accentPrimaryColor
                            }

                            Text {
                                Layout.fillWidth: true
                                text: ev ? (ev.title || "") : ""
                                font.pixelSize: 12
                                font.weight: Font.Medium
                                color: "#1F1F1F"
                                elide: Text.ElideRight
                            }

                            Text {
                                text: ev && ev.isAllDay ? "Journée" : (ev && ev.startDateTime ? Qt.formatTime(ev.startDateTime, "HH:mm") : "")
                                font.pixelSize: 11
                                color: "#5F6368"
                            }
                        }
                    }
                }
            }

            // Day-of-week headers
            GridLayout {
                Layout.fillWidth: true
                columns: 7
                Repeater {
                    model: ["L", "M", "M", "J", "V", "S", "D"]
                    delegate: Text {
                        required property string modelData
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        text: modelData
                        font.pixelSize: 12
                        font.weight: Font.Medium
                        color: "#444746"
                    }
                }
            }

            // Current Month Grid
            GridLayout {
                Layout.fillWidth: true
                columns: 7
                rowSpacing: 3
                columnSpacing: 2

                Repeater {
                    model: calRoot.buildMonthDays(calRoot.displayDate.getFullYear(), calRoot.displayDate.getMonth())
                    delegate: Item {
                        required property var modelData
                        readonly property bool hasEvents: calRoot.eventsFor(modelData.year, modelData.month, modelData.day, calRoot.eventsRevision).length > 0
                        readonly property bool isSelected: calRoot.selectedDate.getFullYear() === modelData.year &&
                                                           calRoot.selectedDate.getMonth() === modelData.month &&
                                                           calRoot.selectedDate.getDate() === modelData.day
                        Layout.fillWidth: true
                        Layout.preferredHeight: 34

                        Rectangle {
                            anchors.centerIn: parent
                            width: 32
                            height: 32
                            radius: 16
                            color: modelData.isToday ? tzHelper.accentColor : (isSelected ? "#E8F0FE" : "transparent")
                            border.width: (!modelData.isToday && isSelected) ? 1 : 0
                            border.color: tzHelper.accentPrimaryColor

                            Text {
                                anchors.centerIn: parent
                                anchors.verticalCenterOffset: hasEvents ? -2 : 0
                                text: modelData.day
                                font.pixelSize: 13
                                font.weight: (modelData.isToday || isSelected) ? Font.Bold : Font.Normal
                                color: modelData.isToday ? tzHelper.accentTextColor : (modelData.inMonth ? "#1F1F1F" : "#747775")
                            }

                            Rectangle {
                                visible: hasEvents
                                anchors.horizontalCenter: parent.horizontalCenter
                                anchors.bottom: parent.bottom
                                anchors.bottomMargin: 3
                                width: 4
                                height: 4
                                radius: 2
                                color: modelData.isToday ? tzHelper.accentTextColor : tzHelper.accentPrimaryColor
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: calRoot.selectedDate = new Date(modelData.year, modelData.month, modelData.day)
                        }
                    }
                }
            }

            // Saved Timezones Cards (when any are configured)
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 6
                visible: calRoot.getTimeZones().length > 0

                Repeater {
                    model: calRoot.getTimeZones()
                    delegate: Rectangle {
                        required property string modelData
                        Layout.fillWidth: true
                        Layout.preferredHeight: 38
                        radius: 14
                        color: "#F8FAFD"

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 12
                            anchors.rightMargin: 12
                            spacing: 8

                            Text {
                                Layout.fillWidth: true
                                text: calRoot.zoneLabel(modelData)
                                font.pixelSize: 13
                                font.weight: Font.Medium
                                color: "#1F1F1F"
                                elide: Text.ElideRight
                            }

                            Text {
                                text: calRoot.formatTimeInZone(modelData)
                                font.pixelSize: 13
                                font.weight: Font.Medium
                                color: tzHelper.accentPrimaryColor
                            }
                        }
                    }
                }
            }

            // Next Month Preview (shown when no timezones or space allows)
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 4
                visible: calRoot.getTimeZones().length === 0

                Text {
                    readonly property date nextM: new Date(calRoot.displayDate.getFullYear(), calRoot.displayDate.getMonth() + 1, 1)
                    text: calRoot.monthNames[nextM.getMonth()]
                    font.pixelSize: 14
                    font.weight: Font.Medium
                    color: "#1F1F1F"
                }

                GridLayout {
                    Layout.fillWidth: true
                    columns: 7
                    rowSpacing: 2
                    columnSpacing: 2

                    Repeater {
                        model: {
                            var nextM = new Date(calRoot.displayDate.getFullYear(), calRoot.displayDate.getMonth() + 1, 1)
                            return calRoot.buildMonthDays(nextM.getFullYear(), nextM.getMonth()).slice(0, 14)
                        }
                        delegate: Item {
                            required property var modelData
                            Layout.fillWidth: true
                            Layout.preferredHeight: 28
                            Text {
                                anchors.centerIn: parent
                                text: modelData.day
                                font.pixelSize: 12
                                color: modelData.inMonth ? "#1F1F1F" : "#747775"
                            }
                        }
                    }
                }
            }

            Item { Layout.fillHeight: true }
        }
    }
}
