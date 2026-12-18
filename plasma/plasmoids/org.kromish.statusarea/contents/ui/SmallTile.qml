import QtQuick
import QtQuick.Layouts

import org.kromish.tray as Kromish

// Half a tile: an icon above a label of two short lines, filled with the accent colour when on.
Rectangle {
    id: tile

    property string icon
    property string label
    property bool active: false

    signal clicked()

    Layout.fillWidth: true
    Layout.fillHeight: true
    radius: 18
    color: active ? Kromish.Theme.accent : (mouse.containsMouse ? Kromish.Theme.controlHover : Kromish.Theme.control)

    ColumnLayout {
        anchors.centerIn: parent
        width: parent.width - 8
        spacing: 2
        ChromeIcons {
            Layout.alignment: Qt.AlignHCenter
            name: tile.icon
            size: 18
            color: tile.active ? Kromish.Theme.accentText : Kromish.Theme.text
        }
        Text {
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignHCenter
            text: tile.label
            font.pixelSize: 10
            lineHeight: 0.95
            color: tile.active ? Kromish.Theme.accentText : Kromish.Theme.text
            elide: Text.ElideRight
        }
    }
    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: tile.clicked()
    }
}
