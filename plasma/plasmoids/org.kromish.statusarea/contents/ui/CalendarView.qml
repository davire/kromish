pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts

import org.kromish.tray as Kromish
import org.kde.plasma.plasmoid
import org.kde.plasma.workspace.calendar as PlasmaCalendar

import "calendar.js" as CalendarMath

Item {
    id: calRoot

    required property var trayModel
    property bool shown: false

    onShownChanged: {
        if (shown) nowDate = new Date()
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

    // The wheel, or a touchpad, over the month: a month every notch, or as much movement of a touchpad
    property real pendingWheel: 0
    Timer { id: wheelRest; interval: 400; onTriggered: calRoot.pendingWheel = 0 }
    function turnMonths(delta) {
        pendingWheel += delta
        wheelRest.restart()
        while (pendingWheel >= 120) { shiftMonth(-1); pendingWheel -= 120 }
        while (pendingWheel <= -120) { shiftMonth(1); pendingWheel += 120 }
    }

    readonly property int weekColumn: 20 // the week numbers, left of the month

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
                        calRoot.displayDate = today
                        calRoot.selectedDate = today
                        calendarBackend.goToYearAndMonth(today.getFullYear(), today.getMonth() + 1)
                        if (calendarBackend.daysModel) calendarBackend.daysModel.update()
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
                        Layout.preferredWidth: 26; Layout.preferredHeight: 26; radius: 13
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

            // Current Month Grid, with the number of each week before it. Scrolling it, with a wheel, a touchpad or a finger, goes through the months.
            RowLayout {
                Layout.fillWidth: true
                spacing: 2
            ColumnLayout {
                Layout.preferredWidth: calRoot.weekColumn
                Layout.maximumWidth: calRoot.weekColumn
                Layout.alignment: Qt.AlignTop
                spacing: 3
                Repeater {
                    model: {
                        var days = CalendarMath.monthDays(calRoot.displayDate.getFullYear(), calRoot.displayDate.getMonth(), calRoot.nowDate)
                        var weeks = []
                        for (var i = 0; i < days.length; i += 7) weeks.push(CalendarMath.isoWeek(days[i].year, days[i].month, days[i].day))
                        return weeks
                    }
                    delegate: Text {
                        required property int modelData
                        Layout.fillWidth: true
                        Layout.preferredHeight: 34
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                        text: modelData
                        font.pixelSize: 10
                        color: Kromish.Theme.textMuted
                        Accessible.name: i18n("Week %1", modelData)
                    }
                }
            }
            GridLayout {
                Layout.fillWidth: true
                columns: 7
                uniformCellWidths: true
                rowSpacing: 3
                columnSpacing: 2


                DragHandler {
                    target: null
                    acceptedDevices: PointerDevice.TouchScreen
                    xAxis.enabled: false
                    grabPermissions: PointerHandler.CanTakeOverFromItems
                    property real swipe: 0
                    onTranslationChanged: swipe = translation.y
                    onActiveChanged: {
                        if (active) return
                        if (swipe < -40) calRoot.shiftMonth(1)
                        else if (swipe > 40) calRoot.shiftMonth(-1)
                        swipe = 0
                    }
                }

                Repeater {
                    model: CalendarMath.monthDays(calRoot.displayDate.getFullYear(), calRoot.displayDate.getMonth(), calRoot.nowDate)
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
                            color: modelData.isToday ? Kromish.Theme.accent : (isSelected ? Kromish.Theme.selection : "transparent")
                            border.width: (!modelData.isToday && isSelected) ? 1 : 0
                            border.color: Kromish.Theme.primary

                            Text {
                                anchors.centerIn: parent
                                anchors.verticalCenterOffset: hasEvents ? -2 : 0
                                text: modelData.day
                                font.pixelSize: 13
                                font.weight: (modelData.isToday || isSelected) ? Font.Bold : Font.Normal
                                color: modelData.isToday ? Kromish.Theme.accentText : (modelData.inMonth ? Kromish.Theme.text : Kromish.Theme.textDisabled)
                            }

                            Rectangle {
                                visible: hasEvents
                                anchors.horizontalCenter: parent.horizontalCenter
                                anchors.bottom: parent.bottom
                                anchors.bottomMargin: 3
                                width: 4
                                height: 4
                                radius: 2
                                color: modelData.isToday ? Kromish.Theme.accentText : Kromish.Theme.primary
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onWheel: function(wheel) { calRoot.turnMonths(wheel.angleDelta.y) }
                            onClicked: {
                                calRoot.selectedDate = new Date(modelData.year, modelData.month, modelData.day)
                                if (!modelData.inMonth) {
                                    calRoot.displayDate = new Date(modelData.year, modelData.month, 1)
                                    calendarBackend.goToYearAndMonth(modelData.year, modelData.month + 1)
                                    if (calendarBackend.daysModel) calendarBackend.daysModel.update()
                                }
                            }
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
                    color: Kromish.Theme.text
                }

                GridLayout {
                    Layout.fillWidth: true
                    columns: 7
                    uniformCellWidths: true
                    rowSpacing: 2
                    columnSpacing: 2

                    Repeater {
                        model: {
                            var nextM = new Date(calRoot.displayDate.getFullYear(), calRoot.displayDate.getMonth() + 1, 1)
                            return CalendarMath.monthDays(nextM.getFullYear(), nextM.getMonth(), calRoot.nowDate).slice(0, 14)
                        }
                        delegate: Item {
                            required property var modelData
                            Layout.fillWidth: true
                            Layout.preferredHeight: 28
                            Text {
                                anchors.centerIn: parent
                                text: modelData.day
                                font.pixelSize: 12
                                color: modelData.inMonth ? Kromish.Theme.text : Kromish.Theme.textDisabled
                            }
                        }
                    }
                }
            }

        }
        }
    }
}
