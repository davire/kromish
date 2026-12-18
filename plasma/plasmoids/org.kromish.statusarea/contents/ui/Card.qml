import QtQuick
import QtQuick.Layouts

import org.kromish.tray as Kromish

// A rounded panel holding a column of content.
Rectangle {
    id: card

    default property alias content: column.data
    property alias spacing: column.spacing
    property int padding: 14

    Layout.fillWidth: true
    implicitHeight: column.implicitHeight + 2 * padding
    radius: 18
    color: Kromish.Theme.card

    ColumnLayout {
        id: column
        anchors.fill: parent
        anchors.margins: card.padding
        spacing: 8
    }
}
