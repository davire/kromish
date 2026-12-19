pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts

import org.kromish.tray as Kromish

// Windows of one application, most recent first, to choose the one to show.
ListView {
    id: windowsRoot

    property var windows: [] // as returned by windowsOf() in main.qml
    signal chosen(var modelIndex)
    signal dismissed()

    readonly property int rowHeight: 44
    readonly property int maxRows: 8

    // The current window comes first: the previous one is the likely choice
    function load(list) {
        windows = list
        currentIndex = Math.min(1, list.length - 1)
        positionViewAtBeginning()
    }

    width: 320
    height: Math.min(windows.length, maxRows) * rowHeight
    Layout.minimumWidth: width
    Layout.maximumWidth: width
    Layout.minimumHeight: height
    Layout.maximumHeight: height

    clip: true
    focus: true
    model: windows
    highlightMoveDuration: 80
    Keys.onReturnPressed: if (currentItem) chosen(windows[currentIndex].modelIndex)
    Keys.onEnterPressed: if (currentItem) chosen(windows[currentIndex].modelIndex)
    Keys.onEscapePressed: dismissed()

    delegate: Rectangle {
        id: row

        required property int index
        required property var modelData

        width: ListView.view.width
        height: windowsRoot.rowHeight
        radius: 12
        color: ListView.isCurrentItem ? Kromish.Theme.selection : "transparent"

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 12
            anchors.rightMargin: 12
            spacing: 10

            Rectangle {
                Layout.preferredWidth: 6
                Layout.preferredHeight: 6
                radius: 3
                color: row.modelData.calling ? Kromish.Theme.attention : (row.modelData.active ? Kromish.Theme.primary : "transparent")
            }

            Text {
                Layout.fillWidth: true
                text: row.modelData.title
                textFormat: Text.PlainText
                font.pixelSize: 13
                font.weight: row.modelData.active ? Font.Medium : Font.Normal
                color: Kromish.Theme.text
                elide: Text.ElideRight
            }

            Rectangle {
                visible: Boolean(row.modelData.desktop)
                Layout.preferredHeight: 20
                Layout.preferredWidth: winVdText.implicitWidth + 12
                radius: 10
                color: Kromish.Theme.pill

                Text {
                    id: winVdText
                    anchors.centerIn: parent
                    text: row.modelData.minimized ? i18n("Minimized · %1", row.modelData.desktop) : row.modelData.desktop
                    textFormat: Text.PlainText
                    font.pixelSize: 11
                    font.weight: Font.Medium
                    color: Kromish.Theme.textSecondary
                }
            }
        }

        MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onEntered: windowsRoot.currentIndex = row.index
            onClicked: windowsRoot.chosen(row.modelData.modelIndex)
        }
    }
}
