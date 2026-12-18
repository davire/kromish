import QtQuick
import QtQuick.Layouts

import org.kromish.tray as Kromish

// A rounded button filled with the primary colour, for the main action of a card.
Rectangle {
    id: button

    property string text
    property int fontSize: 12
    property int minimumWidth: 0

    signal clicked()

    Layout.preferredWidth: Math.max(minimumWidth, label.implicitWidth + 24)
    Layout.preferredHeight: 30
    radius: height / 2
    color: mouse.containsMouse ? Kromish.Theme.primaryHover : Kromish.Theme.primary

    Accessible.role: Accessible.Button
    Accessible.name: text
    Accessible.onPressAction: clicked()

    Text {
        id: label
        anchors.centerIn: parent
        text: button.text
        font.pixelSize: button.fontSize
        font.weight: Font.Medium
        color: Kromish.Theme.primaryText
    }

    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: button.clicked()
    }
}
