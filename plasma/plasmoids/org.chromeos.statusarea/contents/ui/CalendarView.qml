pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts

import org.chromeos.tray as ChromeTray
import org.kde.plasma.plasmoid

Item {
    id: calRoot

    ChromeTray.TrayModel { id: tzHelper }

    property date displayDate: new Date()
    property date nowDate: new Date()
    property bool editingTimezones: false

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
                color: tzBtnMouse.containsMouse || calRoot.editingTimezones ? "#A8C7FA" : "transparent"
                ChromeIcons { anchors.centerIn: parent; name: "settings"; size: 16; color: calRoot.editingTimezones ? "#041E49" : "#444746" }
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
                        color: "#0B57D0"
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
                        color: added ? "#A8C7FA" : "#E6EBF1"
                        Text {
                            id: presetLbl
                            anchors.centerIn: parent
                            text: (added ? "✓ " : "+ ") + calRoot.zoneLabel(modelData)
                            font.pixelSize: 11
                            font.weight: Font.Medium
                            color: added ? "#041E49" : "#1F1F1F"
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
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 8
            visible: !calRoot.editingTimezones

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
                        Layout.fillWidth: true
                        Layout.preferredHeight: 32

                        Rectangle {
                            anchors.centerIn: parent
                            width: 30
                            height: 30
                            radius: 15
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
                                color: "#0B57D0"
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
