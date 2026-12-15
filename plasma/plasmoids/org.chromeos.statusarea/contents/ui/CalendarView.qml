pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts

Item {
    id: calRoot

    property date displayDate: new Date()
    readonly property date today: new Date()

    readonly property var monthNames: [
        "janvier", "février", "mars", "avril", "mai", "juin",
        "juillet", "août", "septembre", "octobre", "novembre", "décembre"
    ]

    function buildMonthDays(year, month) {
        var first = new Date(year, month, 1)
        // Monday = 0 .. Sunday = 6
        var startOffset = (first.getDay() + 6) % 7
        var days = []
        var startDate = new Date(year, month, 1 - startOffset)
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
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 12

        // Header: "décembre 2026" + Today icon + ^ v arrows
        RowLayout {
            Layout.fillWidth: true
            spacing: 6

            Text {
                Layout.fillWidth: true
                text: calRoot.monthNames[calRoot.displayDate.getMonth()] + " " + calRoot.displayDate.getFullYear()
                font.pixelSize: 16
                font.weight: Font.Medium
                color: "#1F1F1F"
            }

            Rectangle {
                Layout.preferredWidth: 32; Layout.preferredHeight: 32; radius: 16
                color: todayBtnMouse.containsMouse ? "#DCE2E9" : "transparent"
                ChromeIcons { anchors.centerIn: parent; name: "calendar"; size: 18; color: "#444746" }
                MouseArea {
                    id: todayBtnMouse
                    anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    onClicked: calRoot.displayDate = new Date()
                }
            }

            Rectangle {
                Layout.preferredWidth: 32; Layout.preferredHeight: 32; radius: 16
                color: prevMouse.containsMouse ? "#DCE2E9" : "transparent"
                ChromeIcons { anchors.centerIn: parent; name: "up"; size: 16; color: "#444746" }
                MouseArea {
                    id: prevMouse
                    anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    onClicked: calRoot.shiftMonth(-1)
                }
            }

            Rectangle {
                Layout.preferredWidth: 32; Layout.preferredHeight: 32; radius: 16
                color: nextMouse.containsMouse ? "#DCE2E9" : "transparent"
                ChromeIcons { anchors.centerIn: parent; name: "down"; size: 16; color: "#444746" }
                MouseArea {
                    id: nextMouse
                    anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    onClicked: calRoot.shiftMonth(1)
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
            rowSpacing: 4
            columnSpacing: 2

            Repeater {
                model: calRoot.buildMonthDays(calRoot.displayDate.getFullYear(), calRoot.displayDate.getMonth())
                delegate: Item {
                    required property var modelData
                    Layout.fillWidth: true
                    Layout.preferredHeight: 34

                    Rectangle {
                        anchors.centerIn: parent
                        width: 32
                        height: 32
                        radius: 16
                        color: modelData.isToday ? "#A8C7FA" : "transparent"

                        Text {
                            anchors.centerIn: parent
                            text: modelData.day
                            font.pixelSize: 13
                            font.weight: modelData.isToday ? Font.Bold : Font.Normal
                            color: modelData.isToday ? "#041E49" : (modelData.inMonth ? "#1F1F1F" : "#747775")
                        }
                    }
                }
            }
        }

        // Next Month Preview Header
        Text {
            readonly property date nextM: new Date(calRoot.displayDate.getFullYear(), calRoot.displayDate.getMonth() + 1, 1)
            text: calRoot.monthNames[nextM.getMonth()]
            font.pixelSize: 15
            font.weight: Font.Medium
            color: "#1F1F1F"
            Layout.topMargin: 4
        }

        // Next Month Preview (first 2 rows)
        GridLayout {
            Layout.fillWidth: true
            columns: 7
            rowSpacing: 4
            columnSpacing: 2

            Repeater {
                model: {
                    var nextM = new Date(calRoot.displayDate.getFullYear(), calRoot.displayDate.getMonth() + 1, 1)
                    return calRoot.buildMonthDays(nextM.getFullYear(), nextM.getMonth()).slice(0, 14)
                }
                delegate: Item {
                    required property var modelData
                    Layout.fillWidth: true
                    Layout.preferredHeight: 32
                    Text {
                        anchors.centerIn: parent
                        text: modelData.day
                        font.pixelSize: 13
                        color: modelData.inMonth ? "#1F1F1F" : "#747775"
                    }
                }
            }
        }

        Item { Layout.fillHeight: true }
    }
}
