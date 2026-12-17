pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts

import org.kromish.tray as Kromish

// A row of choices that opens inside a panel. Each choice is an object with a label.
Rectangle {
    id: bar

    property var choices: []
    signal chosen(var choice)

    Layout.fillWidth: true
    Layout.preferredHeight: 44
    radius: 14
    color: Kromish.Theme.field

    RowLayout {
        anchors.fill: parent
        anchors.margins: 6
        spacing: 4

        Repeater {
            model: bar.choices

            delegate: Rectangle {
                id: choice
                required property var modelData
                Layout.fillWidth: true
                Layout.preferredWidth: choiceLbl.implicitWidth + 10
                Layout.fillHeight: true
                radius: 10
                color: mouse.containsMouse ? Kromish.Theme.hover : "transparent"

                Text {
                    id: choiceLbl
                    anchors.centerIn: parent
                    width: Math.min(implicitWidth, parent.width - 4)
                    horizontalAlignment: Text.AlignHCenter
                    elide: Text.ElideRight
                    text: choice.modelData.label
                    font.pixelSize: 11
                    font.weight: Font.Medium
                    color: Kromish.Theme.text
                }

                MouseArea {
                    id: mouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: bar.chosen(choice.modelData)
                }
            }
        }
    }
}
