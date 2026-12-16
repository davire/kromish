pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts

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
        color: backMouse.containsMouse ? "#DCE2E9" : "#E6EBF1"
        ChromeIcons {
            anchors.centerIn: parent
            name: "back"
            size: 18
            color: "#1F1F1F"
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
        color: "#1F1F1F"
    }

    Rectangle {
        Layout.preferredWidth: 32
        Layout.preferredHeight: 32
        radius: 16
        visible: hdr.showSettings
        color: gearMouse.containsMouse ? "#DCE2E9" : "transparent"
        ChromeIcons {
            anchors.centerIn: parent
            name: "settings"
            size: 18
            color: "#444746"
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
