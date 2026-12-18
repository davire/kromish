pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts

import org.kromish.tray as Kromish
import org.kde.plasma.plasmoid
import org.kde.kirigami as Kirigami
import org.kde.plasma.workspace.calendar as PlasmaCalendar

import "calendar.js" as CalendarMath

Item {
    id: calRoot

    required property var trayModel
    property bool shown: false

    onShownChanged: {
        if (!shown) return
        nowDate = new Date()
        Qt.callLater(() => showWeekOf(nowDate, false)) // opens on today, once its weeks are built
    }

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

    readonly property int desiredHeight: editingTimezones
        ? 410
        : Math.min(600, Math.max(360, Math.ceil(calHeader.implicitHeight + 10 + calNormalCol.implicitHeight + 32)))

    readonly property var monthNames: [
        i18n("January"), i18n("February"), i18n("March"), i18n("April"), i18n("May"), i18n("June"),
        i18n("July"), i18n("August"), i18n("September"), i18n("October"), i18n("November"), i18n("December")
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
        running: calRoot.shown
        repeat: true
        onTriggered: calRoot.nowDate = new Date()
    }

    // An entry is a time zone, optionally followed by the name to show: "Europe/Rome|Florence"
    function formatTimeInZone(tz, now) {
        void now
        return trayModel.formatTimeZone(tz.split("|")[0])
    }

    function zoneLabel(tz) {
        var named = tz.split("|")
        if (named.length > 1 && named[1].trim()) return named[1].trim()
        var parts = named[0].split("/")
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

    // The weeks of the calendar: ten years on each side of today, the rows all of the same height
    readonly property int rowHeight: 37
    readonly property int weekCount: 1044
    readonly property date firstMonday: {
        var today = new Date()
        return new Date(today.getFullYear(), today.getMonth(), today.getDate() - (today.getDay() + 6) % 7 - 7 * (weekCount / 2))
    }
    readonly property int weekColumn: 20 // the week numbers, left of the days

    function mondayOf(index) {
        return new Date(firstMonday.getFullYear(), firstMonday.getMonth(), firstMonday.getDate() + 7 * index)
    }

    function weekIndexOf(date) {
        var day = new Date(date.getFullYear(), date.getMonth(), date.getDate())
        return Math.floor(Math.round((day - firstMonday) / 86400000) / 7)
    }

    // The month shown is the one of the Thursday of the second row: the title follows the scroll
    function followScroll() {
        var row = Math.min(weekCount - 1, Math.max(0, Math.round(weekList.contentY / rowHeight) + 1))
        var monday = mondayOf(row)
        var thursday = new Date(monday.getFullYear(), monday.getMonth(), monday.getDate() + 3)
        if (thursday.getMonth() === displayDate.getMonth() && thursday.getFullYear() === displayDate.getFullYear()) return
        displayDate = new Date(thursday.getFullYear(), thursday.getMonth(), 1)
        calendarBackend.goToYearAndMonth(displayDate.getFullYear(), displayDate.getMonth() + 1)
        if (calendarBackend.daysModel) calendarBackend.daysModel.update()
    }

    // Puts the week of a date in the second row, sliding to it or at once
    function showWeekOf(date, animated) {
        var target = Math.max(0, (weekIndexOf(date) - 1) * rowHeight)
        weekScroll.stop()
        if (!animated) {
            weekList.contentY = target
            return
        }
        weekScroll.from = weekList.contentY
        weekScroll.to = target
        weekScroll.start()
    }

    function shiftMonth(delta) {
        var first = new Date(displayDate.getFullYear(), displayDate.getMonth() + delta, 1)
        // The week holding the first Thursday is the first week of the month
        showWeekOf(new Date(first.getFullYear(), first.getMonth(), 1 + (11 - first.getDay()) % 7), true)
    }

    function isSameDay(a, b) {
        return a.getFullYear() === b.getFullYear() &&
               a.getMonth() === b.getMonth() &&
               a.getDate() === b.getDate()
    }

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
        return out
    }

    function formatSelectedDayTitle() {
        if (isSameDay(selectedDate, nowDate)) return i18n("Today")
        return selectedDate.getDate() + " " + monthNames[selectedDate.getMonth()]
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 10

        // Header: "December 2026" + Timezone config + Today icon + ^ v arrows
        RowLayout {
            id: calHeader
            Layout.fillWidth: true
            spacing: 4

            Text {
                Layout.fillWidth: true
                text: calRoot.monthNames[calRoot.displayDate.getMonth()] + " " + calRoot.displayDate.getFullYear()
                font.pixelSize: 16
                font.weight: Font.Medium
                color: Kromish.Theme.text
            }

            Rectangle {
                Layout.preferredWidth: 30; Layout.preferredHeight: 30; radius: 15
                color: tzBtnMouse.containsMouse || calRoot.editingTimezones ? Kromish.Theme.accent : "transparent"
                ChromeIcons { anchors.centerIn: parent; name: "settings"; size: 16; color: calRoot.editingTimezones ? Kromish.Theme.accentText : Kromish.Theme.textSecondary }
                MouseArea {
                    id: tzBtnMouse
                    anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    onClicked: calRoot.editingTimezones = !calRoot.editingTimezones
                }
            }

            Rectangle {
                Layout.preferredWidth: 30; Layout.preferredHeight: 30; radius: 15
                color: todayBtnMouse.containsMouse ? Kromish.Theme.controlHover : "transparent"
                ChromeIcons { anchors.centerIn: parent; name: "calendar"; size: 17; color: Kromish.Theme.textSecondary }
                MouseArea {
                    id: todayBtnMouse
                    anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        var today = new Date()
                        calRoot.editingTimezones = false
                        calRoot.selectedDate = today
                        calRoot.showWeekOf(today, true)
                    }
                }
            }

            Rectangle {
                Layout.preferredWidth: 30; Layout.preferredHeight: 30; radius: 15
                color: prevMouse.containsMouse ? Kromish.Theme.controlHover : "transparent"
                ChromeIcons { anchors.centerIn: parent; name: "up"; size: 15; color: Kromish.Theme.textSecondary }
                MouseArea {
                    id: prevMouse
                    anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    onClicked: calRoot.shiftMonth(-1)
                }
            }

            Rectangle {
                Layout.preferredWidth: 30; Layout.preferredHeight: 30; radius: 15
                color: nextMouse.containsMouse ? Kromish.Theme.controlHover : "transparent"
                ChromeIcons { anchors.centerIn: parent; name: "down"; size: 15; color: Kromish.Theme.textSecondary }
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
                text: i18n("Saved timezones")
                font.pixelSize: 13
                font.weight: Font.Medium
                color: Kromish.Theme.textSecondary
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 36
                radius: 18
                color: Kromish.Theme.field
                border.width: 1
                border.color: Kromish.Theme.outline

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 12
                    anchors.rightMargin: 8
                    TextInput {
                        id: customTzInput
                        Layout.fillWidth: true
                        font.pixelSize: 13
                        color: Kromish.Theme.text
                        verticalAlignment: TextInput.AlignVCenter
                        onAccepted: {
                            calRoot.addTimeZone(text)
                            text = ""
                        }
                        Text {
                            anchors.fill: parent
                            verticalAlignment: Text.AlignVCenter
                            text: i18n("Add (e.g. America/New_York, or Europe/Rome|Florence to name it)...")
                            font.pixelSize: 12
                            color: Kromish.Theme.textMuted
                            visible: !customTzInput.text
                        }
                    }
                    Rectangle {
                        Layout.preferredWidth: Kromish.Theme.hit(26); Layout.preferredHeight: Kromish.Theme.hit(26); radius: width / 2
                        color: Kromish.Theme.primary
                        Text { anchors.centerIn: parent; text: "+"; font.pixelSize: 14; color: Kromish.Theme.primaryText }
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
                        color: added ? Kromish.Theme.accent : Kromish.Theme.control
                        Text {
                            id: presetLbl
                            anchors.centerIn: parent
                            textFormat: Text.PlainText
                            text: (added ? "✓ " : "+ ") + calRoot.zoneLabel(modelData)
                            font.pixelSize: 11
                            font.weight: Font.Medium
                            color: added ? Kromish.Theme.accentText : Kromish.Theme.text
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

        // Normal Calendar Mode (scrollable when many timezones or 6-week month + events)
        Flickable {
            id: calFlick
            Layout.fillWidth: true
            Layout.fillHeight: true
            visible: !calRoot.editingTimezones
            clip: true
            contentWidth: width
            contentHeight: calNormalCol.implicitHeight
            boundsBehavior: Flickable.StopAtBounds
            interactive: contentHeight > height // otherwise a swipe on the month belongs to the month

        ColumnLayout {
            id: calNormalCol
            width: calFlick.width
            spacing: 8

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
                color: Kromish.Theme.card
                border.width: 1
                border.color: Kromish.Theme.hover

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
                        color: Kromish.Theme.primary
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
                                color: Kromish.Theme.primary
                            }

                            Text {
                                Layout.fillWidth: true
                                textFormat: Text.PlainText
                                text: ev ? (ev.title || "") : ""
                                font.pixelSize: 12
                                font.weight: Font.Medium
                                color: Kromish.Theme.text
                                elide: Text.ElideRight
                            }

                            Text {
                                text: ev && ev.isAllDay ? i18n("All day") : (ev && ev.startDateTime ? Qt.formatTime(ev.startDateTime, "HH:mm") : "")
                                font.pixelSize: 11
                                color: Kromish.Theme.textMuted
                            }
                        }
                    }
                }
            }

            // Day-of-week headers, after the room of the week numbers
            RowLayout {
                Layout.fillWidth: true
                spacing: 2
            Item { Layout.preferredWidth: calRoot.weekColumn; Layout.maximumWidth: calRoot.weekColumn }
            GridLayout {
                Layout.fillWidth: true
                columns: 7
                uniformCellWidths: true
                Repeater {
                    model: [
                        i18nc("Monday", "M"), i18nc("Tuesday", "T"), i18nc("Wednesday", "W"),
                        i18nc("Thursday", "T"), i18nc("Friday", "F"), i18nc("Saturday", "S"), i18nc("Sunday", "S")
                    ]
                    delegate: Text {
                        required property string modelData
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        text: modelData
                        font.pixelSize: 12
                        font.weight: Font.Medium
                        color: Kromish.Theme.textSecondary
                    }
                }
            }
            }

            // The weeks, one after the other: wheel, touchpad and finger scroll them smoothly,
            // and the title follows the month shown. A week number is before each row.
            ListView {
                id: weekList
                Layout.fillWidth: true
                Layout.preferredHeight: calRoot.rowHeight * 6
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                model: calRoot.visible ? calRoot.weekCount : 0 // built only while the calendar shows: the panel opens as fast
                // Rows of the same height: the week shown at the top is contentY / rowHeight
                onContentYChanged: calRoot.followScroll()

                NumberAnimation {
                    id: weekScroll
                    target: weekList
                    property: "contentY"
                    duration: Kirigami.Units.longDuration * 2
                    easing.type: Easing.OutCubic
                }

                delegate: RowLayout {
                    id: weekRow
                    required property int index
                    readonly property date monday: calRoot.mondayOf(index)
                    width: ListView.view.width
                    height: calRoot.rowHeight
                    spacing: 2

                    Text {
                        Layout.preferredWidth: calRoot.weekColumn
                        Layout.maximumWidth: calRoot.weekColumn
                        Layout.fillHeight: true
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                        text: CalendarMath.isoWeek(weekRow.monday.getFullYear(), weekRow.monday.getMonth(), weekRow.monday.getDate())
                        font.pixelSize: 10
                        color: Kromish.Theme.textMuted
                        Accessible.name: i18n("Week %1", text)
                    }

                    Repeater {
                        model: 7
                        delegate: Item {
                            id: dayCell
                            required property int index
                            readonly property date date: new Date(weekRow.monday.getFullYear(), weekRow.monday.getMonth(), weekRow.monday.getDate() + index)
                            readonly property bool inMonth: date.getMonth() === calRoot.displayDate.getMonth() && date.getFullYear() === calRoot.displayDate.getFullYear()
                            readonly property bool isToday: date.toDateString() === calRoot.nowDate.toDateString()
                            readonly property bool isSelected: date.toDateString() === calRoot.selectedDate.toDateString()
                            readonly property bool hasEvents: calRoot.eventsFor(date.getFullYear(), date.getMonth(), date.getDate(), calRoot.eventsRevision).length > 0
                            Layout.fillWidth: true
                            Layout.fillHeight: true

                            // A thin line where a month begins: over its first seven days, and before
                            // its first day when that is not a Monday, as a step between two weeks
                            readonly property bool monthStarts: date.getDate() === 1 && index > 0
                            Rectangle {
                                visible: dayCell.date.getDate() <= 7
                                x: dayCell.monthStarts ? -1 : 0
                                width: parent.width + (dayCell.index < 6 ? weekRow.spacing : 0) - x
                                height: 1
                                color: Kromish.Theme.outline
                            }
                            Rectangle {
                                visible: dayCell.monthStarts
                                x: -1
                                width: 1
                                height: parent.height
                                color: Kromish.Theme.outline
                            }

                            Rectangle {
                                anchors.centerIn: parent
                                width: 32
                                height: 32
                                radius: 16
                                color: dayCell.isToday ? Kromish.Theme.accent : (dayCell.isSelected ? Kromish.Theme.selection : "transparent")
                                border.width: (!dayCell.isToday && dayCell.isSelected) ? 1 : 0
                                border.color: Kromish.Theme.primary

                                Text {
                                    anchors.centerIn: parent
                                    anchors.verticalCenterOffset: dayCell.hasEvents ? -2 : 0
                                    text: dayCell.date.getDate()
                                    font.pixelSize: 13
                                    font.weight: (dayCell.isToday || dayCell.isSelected) ? Font.Bold : Font.Normal
                                    color: dayCell.isToday ? Kromish.Theme.accentText : (dayCell.inMonth ? Kromish.Theme.text : Kromish.Theme.textDisabled)
                                    Behavior on color { ColorAnimation { duration: Kirigami.Units.shortDuration } }
                                }

                                Rectangle {
                                    visible: dayCell.hasEvents
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    anchors.bottom: parent.bottom
                                    anchors.bottomMargin: 3
                                    width: 4
                                    height: 4
                                    radius: 2
                                    color: dayCell.isToday ? Kromish.Theme.accentText : Kromish.Theme.primary
                                }
                            }

                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: calRoot.selectedDate = dayCell.date
                            }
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
                        color: Kromish.Theme.card

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 12
                            anchors.rightMargin: 12
                            spacing: 8

                            Text {
                                Layout.fillWidth: true
                                textFormat: Text.PlainText
                                text: calRoot.zoneLabel(modelData)
                                font.pixelSize: 13
                                font.weight: Font.Medium
                                color: Kromish.Theme.text
                                elide: Text.ElideRight
                            }

                            Text {
                                text: calRoot.formatTimeInZone(modelData, calRoot.nowDate)
                                font.pixelSize: 13
                                font.weight: Font.Medium
                                color: Kromish.Theme.primary
                            }
                        }
                    }
                }
            }

        }
        }
    }
}
