import QtQuick
import QtQuick.Layouts

import org.kromish.tray as Kromish

// A card holding one switch: an optional icon, a label, and the switch at the end.
Rectangle {
    id: card

    property string icon
    property string label
    property bool checked: false

    signal toggled()

    Layout.fillWidth: true
    Layout.preferredHeight: 54
    radius: 18
    color: Kromish.Theme.card

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: 16
        anchors.rightMargin: 16
        spacing: 12
        ChromeIcons { visible: card.icon !== ""; name: card.icon; size: 20; color: Kromish.Theme.text }
        Text {
            Layout.fillWidth: true
            textFormat: Text.PlainText
            text: card.label
            font.pixelSize: 14
            font.weight: Font.Medium
            color: Kromish.Theme.text
            elide: Text.ElideRight
        }
        PillSwitch {
            checked: card.checked
            onToggled: card.toggled()
        }
    }
}
