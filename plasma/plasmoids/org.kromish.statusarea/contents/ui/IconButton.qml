import QtQuick
import QtQuick.Layouts

import org.kromish.tray as Kromish

// A round button with an icon of ChromeIcons. "active" fills it with the accent colour.
Rectangle {
    id: button

    property string icon: ""
    property int iconSize: 18
    property bool active: false
    property bool filled: false // a round background even at rest
    property string toolTip: "" // read by screen readers; shown by the caller if it wants
    signal clicked()

    Layout.preferredWidth: Kromish.Theme.hit(32)
    Layout.preferredHeight: Kromish.Theme.hit(32)
    implicitWidth: Kromish.Theme.hit(32)
    implicitHeight: Kromish.Theme.hit(32)
    radius: width / 2
    color: active ? Kromish.Theme.accent : (mouse.containsMouse ? Kromish.Theme.controlHover : (filled ? Kromish.Theme.control : "transparent"))

    Accessible.role: Accessible.Button
    Accessible.name: toolTip
    Accessible.onPressAction: clicked()

    ChromeIcons {
        anchors.centerIn: parent
        name: button.icon
        size: button.iconSize
        color: button.active ? Kromish.Theme.accentText : Kromish.Theme.textSecondary
    }

    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: button.clicked()
    }
}
