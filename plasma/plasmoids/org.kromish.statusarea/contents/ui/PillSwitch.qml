pragma ComponentBehavior: Bound

import QtQuick

import org.kromish.tray as Kromish

Item {
    id: sw
    property bool checked: false
    signal toggled()

    implicitWidth: 44
    implicitHeight: 24
    width: 44
    height: 24

    Rectangle {
        anchors.fill: parent
        radius: 12
        color: sw.checked ? Kromish.Theme.primary : Kromish.Theme.hover
        border.width: sw.checked ? 0 : 1.5
        border.color: Kromish.Theme.textDisabled

        Behavior on color { ColorAnimation { duration: 150 } }

        Rectangle {
            width: sw.checked ? 16 : 12
            height: sw.checked ? 16 : 12
            radius: width / 2
            anchors.verticalCenter: parent.verticalCenter
            x: sw.checked ? parent.width - width - 4 : 6
            color: sw.checked ? Kromish.Theme.primaryText : Kromish.Theme.textDisabled

            Behavior on x { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
            Behavior on width { NumberAnimation { duration: 150 } }
            Behavior on height { NumberAnimation { duration: 150 } }
        }
    }

    MouseArea {
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        onClicked: sw.toggled()
    }
}
