pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts

import org.kde.kdeconnect as KDEConnect

Item {
    id: phoneRoot

    signal closeRequested()
    signal runCommand(string cmd)

    KDEConnect.DevicesModel {
        id: devicesModel
        displayFilter: KDEConnect.DevicesModel.Paired | KDEConnect.DevicesModel.Reachable
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 14

        RowLayout {
            Layout.fillWidth: true
            Item { Layout.fillWidth: true }
            Rectangle {
                Layout.preferredWidth: 32; Layout.preferredHeight: 32; radius: 16
                color: phGearMouse.containsMouse ? "#DCE2E9" : "transparent"
                ChromeIcons { anchors.centerIn: parent; name: "settings"; size: 18; color: "#444746" }
                MouseArea {
                    id: phGearMouse
                    anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        phoneRoot.closeRequested()
                        phoneRoot.runCommand("kdeconnect-app")
                    }
                }
            }
        }

        // Empty / Setup State (matches PXL_20261215_184721397.jpg)
        ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            visible: devicesModel.count === 0
            spacing: 12

            // Minimalist Phone Hub illustration
            Item {
                Layout.alignment: Qt.AlignHCenter
                Layout.preferredWidth: 160
                Layout.preferredHeight: 120

                Rectangle {
                    anchors.centerIn: parent
                    width: 110; height: 80; radius: 16
                    color: "#D3E3FD"
                }
                Rectangle {
                    anchors.centerIn: parent
                    anchors.horizontalCenterOffset: 24
                    width: 56; height: 94; radius: 10
                    color: "#FFFFFF"
                    border.width: 2; border.color: "#8AB4F8"
                }
                Rectangle {
                    anchors.centerIn: parent
                    anchors.horizontalCenterOffset: -18
                    anchors.verticalCenterOffset: 10
                    width: 64; height: 42; radius: 6
                    color: "#4285F4"
                }
                Rectangle {
                    x: 112; y: 12
                    width: 20; height: 20; radius: 10
                    color: "#F9AB00"
                }
            }

            Text {
                Layout.fillWidth: true
                text: "Activer Phone Hub"
                font.pixelSize: 15
                font.weight: Font.Medium
                color: "#1F1F1F"
            }

            Text {
                Layout.fillWidth: true
                text: "Connectez votre téléphone via KDE Connect pour partager vos fichiers, recevoir vos notifications et localiser votre appareil."
                font.pixelSize: 12
                color: "#444746"
                wrapMode: Text.WordWrap
            }

            Item { Layout.fillHeight: true }

            RowLayout {
                Layout.fillWidth: true
                Item { Layout.fillWidth: true }
                Rectangle {
                    Layout.preferredWidth: 116
                    Layout.preferredHeight: 36
                    radius: 18
                    color: "#0B57D0"
                    Text {
                        anchors.centerIn: parent
                        text: "Commencer"
                        font.pixelSize: 13
                        font.weight: Font.Medium
                        color: "#FFFFFF"
                    }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            phoneRoot.closeRequested()
                            phoneRoot.runCommand("kdeconnect-app")
                        }
                    }
                }
            }
        }

        // Connected Devices State
        ListView {
            Layout.fillWidth: true
            Layout.fillHeight: true
            visible: devicesModel.count > 0
            spacing: 10
            model: devicesModel
            delegate: Rectangle {
                required property string name
                width: ListView.view.width
                height: 64
                radius: 18
                color: "#F8FAFD"
                RowLayout {
                    anchors.fill: parent
                    anchors.margins: 14
                    spacing: 12
                    ChromeIcons { name: "phone"; size: 22; color: "#0B57D0" }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2
                        Text { text: name || "Téléphone"; font.pixelSize: 14; font.weight: Font.Medium; color: "#1F1F1F" }
                        Text { text: "Connecté via KDE Connect"; font.pixelSize: 11; color: "#137333" }
                    }
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        phoneRoot.closeRequested()
                        phoneRoot.runCommand("kdeconnect-app")
                    }
                }
            }
        }
    }
}
