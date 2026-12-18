.pragma library

// ISO 8601 number of the week of a date: weeks start on Monday, and the first one holds a Thursday.
function isoWeek(year, month, day) {
    var date = new Date(Date.UTC(year, month, day))
    var weekday = (date.getUTCDay() + 6) % 7
    date.setUTCDate(date.getUTCDate() - weekday + 3) // the Thursday of that week decides the year
    var firstThursday = new Date(Date.UTC(date.getUTCFullYear(), 0, 4))
    return 1 + Math.round(((date - firstThursday) / 86400000 - 3 + (firstThursday.getUTCDay() + 6) % 7) / 7)
}
