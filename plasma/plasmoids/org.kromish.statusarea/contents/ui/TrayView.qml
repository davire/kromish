pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts

import org.kde.kirigami as Kirigami
import org.kde.plasma.plasmoid

import org.kromish.tray as Kromish

Item {
    id: trayRoot

    required property var trayModel
    signal closeRequested()

    function isPinned(itemId) {
        var list = Plasmoid.configuration.pinnedTrayIds || []
        return list.indexOf(itemId) !== -1
    }

    function togglePin(itemId) {
        if (!itemId) return
        var list = (Plasmoid.configuration.pinnedTrayIds || []).slice()
        var idx = list.indexOf(itemId)
        if (idx === -1) {
            list.push(itemId)
        } else {
            list.splice(idx, 1)
        }
        Plasmoid.configuration.pinnedTrayIds = list
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 10

        // Header
        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            Text {
                Layout.fillWidth: true
                text: "Applications en arrière-plan"
                font.pixelSize: 15
                font.weight: Font.Medium
                color: Kromish.Theme.text
            }

            Rectangle {
                Layout.preferredWidth: 30; Layout.preferredHeight: 30; radius: 15
                color: refMouse.containsMouse ? Kromish.Theme.controlHover : "transparent"
                Text { anchors.centerIn: parent; text: "↻"; font.pixelSize: 14; color: Kromish.Theme.textSecondary }
                MouseArea {
                    id: refMouse
                    anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    onClicked: trayRoot.trayModel.refresh()
                }
            }
        }

        Text {
            visible: trayRoot.trayModel.count === 0
            Layout.fillWidth: true
            Layout.fillHeight: true
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            text: "Aucune application en arrière-plan"
            font.pixelSize: 13
            color: Kromish.Theme.textMuted
        }

        // 3-Column ChromeOS Card Grid
        GridView {
            id: trayGrid
            Layout.fillWidth: true
            Layout.fillHeight: true
            visible: trayRoot.trayModel.count > 0
            clip: true
            cellWidth: Math.floor(width / 3)
            cellHeight: 84
            model: trayRoot.trayModel

            delegate: Item {
                required property int index
                required property string itemId
                required property string title
                required property string iconName
                required property string iconDataUrl

                width: trayGrid.cellWidth
                height: trayGrid.cellHeight

                Rectangle {
                    anchors.fill: parent
                    anchors.margins: 4
                    radius: 16
                    color: cardMouse.containsMouse ? Kromish.Theme.control : Kromish.Theme.card
                    border.width: trayRoot.isPinned(itemId) ? 1 : 0
                    border.color: Kromish.Theme.accent

                    MouseArea {
                        id: cardMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                        cursorShape: Qt.PointingHandCursor
                        onClicked: function(mouse) {
                            if (mouse.button === Qt.RightButton) {
                                trayRoot.trayModel.contextMenu(index)
                            } else {
                                trayRoot.trayModel.activate(index)
                                trayRoot.closeRequested()
                            }
                        }
                    }

                    // Pin / Unpin button (top-right)
                    Rectangle {
                        anchors.top: parent.top
                        anchors.right: parent.right
                        anchors.margins: 4
                        width: 22
                        height: 22
                        radius: 11
                        color: trayRoot.isPinned(itemId) ? Kromish.Theme.accent : (pinMouse.containsMouse ? Kromish.Theme.controlHover : "transparent")
                        z: 2

                        Text {
                            anchors.centerIn: parent
                            text: trayRoot.isPinned(itemId) ? "★" : "☆"
                            font.pixelSize: 11
                            color: trayRoot.isPinned(itemId) ? Kromish.Theme.accentText : Kromish.Theme.textMuted
                        }

                        MouseArea {
                            id: pinMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: trayRoot.togglePin(itemId || title)
                        }
                    }

                    ColumnLayout {
                        anchors.centerIn: parent
                        width: parent.width - 12
                        spacing: 5

                        Image {
                            Layout.alignment: Qt.AlignHCenter
                            Layout.preferredWidth: 26
                            Layout.preferredHeight: 26
                            visible: iconDataUrl !== ""
                            source: iconDataUrl
                            fillMode: Image.PreserveAspectFit
                            smooth: true
                        }

                        Kirigami.Icon {
                            Layout.alignment: Qt.AlignHCenter
                            Layout.preferredWidth: 26
                            Layout.preferredHeight: 26
                            visible: iconDataUrl === ""
                            source: iconName !== "" ? iconName : "application-x-executable"
                        }

                        Text {
                            Layout.fillWidth: true
                            horizontalAlignment: Text.AlignHCenter
                            textFormat: Text.PlainText
                            text: title || itemId || "App"
                            font.pixelSize: 11
                            color: Kromish.Theme.text
                            elide: Text.ElideRight
                            maximumLineCount: 1
                        }
                    }
                }
            }
        }

        Text {
            text: "Clic gauche : ouvrir  •  Clic droit : menu  •  ☆ : épingler sur la barre"
            font.pixelSize: 11
            color: Kromish.Theme.textMuted
            horizontalAlignment: Text.AlignHCenter
            Layout.fillWidth: true
        }
    }
}
