import QtQuick
import "calendar.js" as CalendarMath

// For each month of ten years: "year-month weeks daysOfTheMonth firstWeekday todayCount"
Item {
    Component.onCompleted: {
        var today = new Date(2027, 7, 31)
        for (var i = 0; i < 120; i++) {
            var month = new Date(2024, i, 1)
            var days = CalendarMath.monthDays(month.getFullYear(), month.getMonth(), today)
            console.log("MONTH", month.getFullYear() + "-" + (month.getMonth() + 1), days.length / 7,
                days.filter(d => d.inMonth).length, new Date(days[0].year, days[0].month, days[0].day).getDay(),
                days.filter(d => d.isToday).length)
        }
        // ISO week of each day of 2024 to 2033, to compare with Python
        for (var d = new Date(2024, 0, 1); d.getFullYear() < 2034; d.setDate(d.getDate() + 1))
            console.log("WEEK", d.getFullYear() + "-" + (d.getMonth() + 1) + "-" + d.getDate(), CalendarMath.isoWeek(d.getFullYear(), d.getMonth(), d.getDate()))
        Qt.callLater(Qt.quit)
    }
}
