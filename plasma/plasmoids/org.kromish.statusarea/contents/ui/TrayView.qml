pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts

import org.kde.plasma.plasmoid

import org.kromish.tray as Kromish

Item {
    id: trayRoot

    required property var trayModel
    signal closeRequested()

    property string hint: "" // explains the button under the pointer

    function isPinned(itemId) {
        return (Plasmoid.configuration.pinnedTrayIds || []).indexOf(itemId) !== -1
    }

    function isColored(itemId) {
        return (Plasmoid.configuration.coloredTrayIds || []).indexOf(itemId) !== -1
    }

    // Returns a copy of the list with the item added, or removed if it was there
    function toggled(list, itemId) {
        var rest = (list || []).filter(id => id !== itemId)
        return rest.length === (list || []).length ? rest.concat(itemId) : rest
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
                text: i18n("Background apps")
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
            text: i18n("No background apps")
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
                id: card
                required property int index
                required property string itemId
                required property string title
                required property string iconName
                required property string iconDataUrl
                required property string iconColorDataUrl
                required property bool alerting
                readonly property string key: itemId || title

                width: trayGrid.cellWidth
                height: trayGrid.cellHeight

                Rectangle {
                    anchors.fill: parent
                    anchors.margins: 4
                    radius: 16
                    color: cardMouse.containsMouse ? Kromish.Theme.control : Kromish.Theme.card
                    border.width: trayRoot.isPinned(key) ? 1 : 0
                    border.color: Kromish.Theme.accent

                    MouseArea {
                        id: cardMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                        cursorShape: Qt.PointingHandCursor
                        // A finger has no right button: held still, it opens the menu
                        onPressAndHold: function(mouse) {
                            if (mouse.source !== Qt.MouseEventNotSynthesized) trayRoot.trayModel.contextMenu(index)
                            else mouse.accepted = false
                        }
                        onClicked: function(mouse) {
                            if (mouse.button === Qt.RightButton) {
                                trayRoot.trayModel.contextMenu(index)
                            } else {
                                trayRoot.trayModel.activate(index)
                                trayRoot.closeRequested()
                            }
                        }
                    }

                    HoverHandler { id: cardHover }

                    // Colour / grey button, shown on hover
                    Rectangle {
                        anchors.top: parent.top
                        anchors.left: parent.left
                        anchors.margins: 4
                        width: 22
                        height: 22
                        radius: 11
                        visible: cardHover.hovered && iconDataUrl !== ""
                        color: colorMouse.containsMouse ? Kromish.Theme.controlHover : "transparent"
                        z: 2

                        Row {
                            anchors.centerIn: parent
                            spacing: 1.5
                            Repeater {
                                model: ["#EA4335", "#FBBC04", "#34A853"]
                                delegate: Rectangle {
                                    required property string modelData
                                    width: 4
                                    height: 4
                                    radius: 2
                                    color: trayRoot.isColored(key) ? modelData : Kromish.Theme.textMuted
                                }
                            }
                        }

                        MouseArea {
                            id: colorMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onContainsMouseChanged: trayRoot.hint = containsMouse
                                ? (trayRoot.isColored(key) ? "Afficher l'icône en gris" : "Afficher l'icône en couleur") : ""
                            onClicked: {
                                Plasmoid.configuration.coloredTrayIds = trayRoot.toggled(Plasmoid.configuration.coloredTrayIds, key)
                                trayRoot.hint = trayRoot.isColored(key) ? "Afficher l'icône en gris" : "Afficher l'icône en couleur"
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
                        color: trayRoot.isPinned(key) ? Kromish.Theme.accent : (pinMouse.containsMouse ? Kromish.Theme.controlHover : "transparent")
                        z: 2

                        Text {
                            anchors.centerIn: parent
                            text: trayRoot.isPinned(key) ? "★" : "☆"
                            font.pixelSize: 11
                            color: trayRoot.isPinned(key) ? Kromish.Theme.accentText : Kromish.Theme.textMuted
                        }

                        MouseArea {
                            id: pinMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: Plasmoid.configuration.pinnedTrayIds = trayRoot.toggled(Plasmoid.configuration.pinnedTrayIds, key)
                        }
                    }

                    ColumnLayout {
                        anchors.centerIn: parent
                        width: parent.width - 12
                        spacing: 5

                        TrayIcon {
                            Layout.alignment: Qt.AlignHCenter
                            Layout.preferredWidth: 26
                            Layout.preferredHeight: 26
                            itemId: card.key
                            iconName: card.iconName
                            iconDataUrl: card.iconDataUrl
                            iconColorDataUrl: card.iconColorDataUrl
                            alerting: card.alerting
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
            text: trayRoot.hint || i18n("Left click: open  •  Right click: menu  •  ☆: pin to shelf")
            font.pixelSize: 11
            color: Kromish.Theme.textMuted
            horizontalAlignment: Text.AlignHCenter
            Layout.fillWidth: true
        }
    }
}
