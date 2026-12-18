import QtQuick
import "calendar.js" as CalendarMath

// The ISO week of each day of 2024 to 2033, to compare with Python
Item {
    Component.onCompleted: {
        for (var d = new Date(2024, 0, 1); d.getFullYear() < 2034; d.setDate(d.getDate() + 1))
            console.log("WEEK", d.getFullYear() + "-" + (d.getMonth() + 1) + "-" + d.getDate(), CalendarMath.isoWeek(d.getFullYear(), d.getMonth(), d.getDate()))
        Qt.callLater(Qt.quit)
    }
}
