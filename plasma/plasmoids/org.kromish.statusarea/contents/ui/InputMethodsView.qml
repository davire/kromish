pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts

import org.kromish.tray as Kromish

Item {
    id: inputRoot

    required property var trayModel
    signal closeRequested()
    signal runCommand(string cmd)

    ColumnLayout {
        anchors.fill: parent
        spacing: 12

        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            Text {
                Layout.fillWidth: true
                text: "Modes de saisie"
                font.pixelSize: 15
                font.weight: Font.Medium
                color: Kromish.Theme.text
            }
            Rectangle {
                Layout.preferredWidth: 32; Layout.preferredHeight: 32; radius: 16
                color: kbdGearMouse.containsMouse ? Kromish.Theme.controlHover : "transparent"
                ChromeIcons { anchors.centerIn: parent; name: "settings"; size: 18; color: Kromish.Theme.textSecondary }
                MouseArea {
                    id: kbdGearMouse
                    anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        inputRoot.closeRequested()
                        inputRoot.runCommand("systemsettings kcm_keyboard")
                    }
                }
            }
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            radius: 18
            color: Kromish.Theme.card

            ListView {
                anchors.fill: parent
                anchors.margins: 10
                clip: true
                spacing: 4
                model: inputRoot.trayModel ? inputRoot.trayModel.keyboardLayouts : []

                delegate: Rectangle {
                    required property var modelData
                    readonly property bool selected: inputRoot.trayModel && inputRoot.trayModel.currentLayoutIndex === modelData.index
                    width: ListView.view.width
                    height: 44
                    radius: 12
                    color: layMouse.containsMouse ? Kromish.Theme.control : "transparent"

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 12
                        spacing: 12

                        Text {
                            Layout.preferredWidth: 36
                            text: modelData.code || ""
                            font.pixelSize: 12
                            font.weight: Font.Bold
                            color: selected ? Kromish.Theme.primary : Kromish.Theme.textSecondary
                        }

                        Text {
                            Layout.fillWidth: true
                            text: modelData.name || ""
                            font.pixelSize: 13
                            font.weight: selected ? Font.Medium : Font.Normal
                            color: Kromish.Theme.text
                            elide: Text.ElideRight
                        }

                        ChromeIcons {
                            visible: selected
                            name: "check"
                            size: 16
                            color: Kromish.Theme.primary
                        }
                    }

                    MouseArea {
                        id: layMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (inputRoot.trayModel) {
                                inputRoot.trayModel.setKeyboardLayout(modelData.index)
                            }
                        }
                    }
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            Rectangle {
                Layout.preferredWidth: 34; Layout.preferredHeight: 34; radius: 17
                color: emojiMouse.containsMouse ? Kromish.Theme.controlHover : "transparent"
                Text { anchors.centerIn: parent; text: "☺"; font.pixelSize: 17; color: Kromish.Theme.textSecondary }
                MouseArea {
                    id: emojiMouse
                    anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        inputRoot.closeRequested()
                        inputRoot.runCommand("plasma-emojier")
                    }
                }
            }
            Item { Layout.fillWidth: true }
        }
    }
}
