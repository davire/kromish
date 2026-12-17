.pragma library

// Days shown for a month, from the Monday of its first week to the Sunday of its last one:
// 4 to 6 full weeks. `month` starts at 0, `today` is the date to highlight.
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
