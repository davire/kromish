import QtQuick
import QtQuick.Layouts

import org.kromish.tray as Kromish

// A row of a list of devices or connections: icon, name, detail, and a word at the end.
// Names come from outside, so they are shown as plain text.
Rectangle {
    id: row

    property string icon
    property string title
    property string subtitle
    property string trailing
    property color iconColor: Kromish.Theme.textSecondary
    property color subtitleColor: Kromish.Theme.textMuted
    property color trailingColor: Kromish.Theme.primary
    property bool selected: false

    signal clicked()

    width: ListView.view ? ListView.view.width : implicitWidth
    height: 48
    radius: 14
    color: selected ? Kromish.Theme.selection : (mouse.containsMouse ? Kromish.Theme.control : "transparent")

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: 12
        anchors.rightMargin: 12
        spacing: 10

        ChromeIcons { name: row.icon; size: 18; color: row.iconColor }
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 1
            Text {
                Layout.fillWidth: true
                textFormat: Text.PlainText
                text: row.title
                font.pixelSize: 13
                font.weight: Font.Medium
                color: Kromish.Theme.text
                elide: Text.ElideRight
            }
            Text {
                Layout.fillWidth: true
                textFormat: Text.PlainText
                text: row.subtitle
                font.pixelSize: 11
                color: row.subtitleColor
                elide: Text.ElideRight
            }
        }
        Text {
            text: row.trailing
            font.pixelSize: 12
            font.weight: Font.Medium
            color: row.trailingColor
        }
    }

    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: row.clicked()
    }
}
