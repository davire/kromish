import QtQuick
import QtQuick.Layouts

import org.kromish.tray as Kromish

// Title of a group of rows inside a card.
Text {
    Layout.fillWidth: true
    font.pixelSize: 12
    font.weight: Font.Medium
    color: Kromish.Theme.textSecondary
    elide: Text.ElideRight
}
