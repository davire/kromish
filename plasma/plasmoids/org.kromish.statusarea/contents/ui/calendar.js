.pragma library

// Days shown for a month, from the Monday of its first week to the Sunday of its last one:
// 4 to 6 full weeks. `month` starts at 0, `today` is the date to highlight.
// ISO 8601 number of the week of a date: weeks start on Monday, and the first one holds a Thursday.
function isoWeek(year, month, day) {
    var date = new Date(Date.UTC(year, month, day))
    var weekday = (date.getUTCDay() + 6) % 7
    date.setUTCDate(date.getUTCDate() - weekday + 3) // the Thursday of that week decides the year
    var firstThursday = new Date(Date.UTC(date.getUTCFullYear(), 0, 4))
    return 1 + Math.round(((date - firstThursday) / 86400000 - 3 + (firstThursday.getUTCDay() + 6) % 7) / 7)
}

function monthDays(year, month, today) {
    var offset = (new Date(year, month, 1).getDay() + 6) % 7
    var length = new Date(year, month + 1, 0).getDate()
    var days = []
    for (var i = 0; i < Math.ceil((offset + length) / 7) * 7; i++) {
        var date = new Date(year, month, 1 - offset + i)
        days.push({
            day: date.getDate(),
            month: date.getMonth(),
            year: date.getFullYear(),
            inMonth: date.getMonth() === month,
            isToday: date.toDateString() === today.toDateString()
        })
    }
    return days
}
