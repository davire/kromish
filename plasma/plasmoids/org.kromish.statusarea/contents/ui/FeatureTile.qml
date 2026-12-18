import QtQuick
import QtQuick.Layouts

import org.kromish.tray as Kromish

// A tile with an icon, a title and a state, filled with the accent colour when on.
// With a chevron, a click on it opens the tile's page and a click elsewhere toggles it,
// unless the whole tile opens the page.
Rectangle {
    id: tile

    property string icon
    property string title
    property string subtitle
    property bool active: false
    property bool chevron: true
    property bool wholeTileOpens: false // the chevron is only a hint: a click anywhere opens
    property color restColor: Kromish.Theme.control

    signal toggled()
    signal opened()

    Layout.preferredHeight: 60
    radius: 18
    color: active ? Kromish.Theme.accent : (mouse.containsMouse && wholeTileOpens ? Kromish.Theme.controlHover : restColor)

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: 14
        anchors.rightMargin: 12
        spacing: 10

        ChromeIcons {
            name: tile.icon
            size: 20
            color: tile.active ? Kromish.Theme.accentText : Kromish.Theme.text
        }
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 1
            Text {
                Layout.fillWidth: true
                textFormat: Text.PlainText
                text: tile.title
                font.pixelSize: 13
                font.weight: Font.Medium
                color: tile.active ? Kromish.Theme.accentText : Kromish.Theme.text
                elide: Text.ElideRight
            }
            Text {
                Layout.fillWidth: true
                visible: text !== ""
                textFormat: Text.PlainText
                text: tile.subtitle
                font.pixelSize: 11
                color: tile.active ? Kromish.Theme.accentText : Kromish.Theme.textSecondary
                opacity: 0.85
                elide: Text.ElideRight
            }
        }
        ChromeIcons {
            visible: tile.chevron
            name: "forward"
            size: 16
            color: tile.active ? Kromish.Theme.accentText : Kromish.Theme.textSecondary
        }
    }

    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: function(click) {
            if (tile.wholeTileOpens || (tile.chevron && click.x > width - 38)) tile.opened()
            else tile.toggled()
        }
    }
}
