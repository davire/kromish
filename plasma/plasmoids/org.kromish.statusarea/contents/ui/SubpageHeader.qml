pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts

import org.kromish.tray as Kromish

RowLayout {
    id: hdr
    property string title: ""
    property bool showSettings: true
    signal backClicked()
    signal settingsClicked()

    Layout.fillWidth: true
    Layout.preferredHeight: 36
    spacing: 8

    Rectangle {
        Layout.preferredWidth: 32
        Layout.preferredHeight: 32
        radius: 16
        color: backMouse.containsMouse ? Kromish.Theme.controlHover : Kromish.Theme.control
        ChromeIcons {
            anchors.centerIn: parent
            name: "back"
            size: 18
            color: Kromish.Theme.text
        }
        MouseArea {
            id: backMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: hdr.backClicked()
        }
    }

    Text {
        Layout.fillWidth: true
        horizontalAlignment: Text.AlignHCenter
        text: hdr.title
        font.pixelSize: 15
        font.weight: Font.Medium
        color: Kromish.Theme.text
    }

    Rectangle {
        Layout.preferredWidth: 32
        Layout.preferredHeight: 32
        radius: 16
        visible: hdr.showSettings
        color: gearMouse.containsMouse ? Kromish.Theme.controlHover : "transparent"
        ChromeIcons {
            anchors.centerIn: parent
            name: "settings"
            size: 18
            color: Kromish.Theme.textSecondary
        }
        MouseArea {
            id: gearMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: hdr.settingsClicked()
        }
    }
}
