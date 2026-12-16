pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts

import org.kde.kdeconnect as KDEConnect

Item {
    id: phoneRoot

    required property var trayModel
    signal closeRequested()
    signal runCommand(string cmd)

    KDEConnect.DevicesModel {
        id: devicesModel
        displayFilter: KDEConnect.DevicesModel.Paired | KDEConnect.DevicesModel.Reachable
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 12

        // Empty / Setup State (matches PXL_20261215_184721397.jpg)
        ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            visible: devicesModel.count === 0
            spacing: 12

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

            // Minimalist Phone Hub illustration
            Item {
                Layout.alignment: Qt.AlignHCenter
                Layout.preferredWidth: 160
                Layout.preferredHeight: 110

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

        // Connected Devices State (ChromeOS Phone Hub + KDE Connect actions)
        ListView {
            Layout.fillWidth: true
            Layout.fillHeight: true
            visible: devicesModel.count > 0
            spacing: 12
            clip: true
            model: devicesModel

            delegate: ColumnLayout {
                required property string name
                required property string deviceId
                width: ListView.view.width
                spacing: 12

                // Header: Device Name + Battery % + Settings
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    Text {
                        Layout.fillWidth: true
                        text: name || "Téléphone"
                        font.pixelSize: 15
                        font.weight: Font.Medium
                        color: "#1F1F1F"
                        elide: Text.ElideRight
                    }
                    RowLayout {
                        spacing: 4
                        readonly property int bat: phoneRoot.trayModel ? phoneRoot.trayModel.phoneBattery(deviceId) : -1
                        readonly property bool chg: phoneRoot.trayModel ? phoneRoot.trayModel.phoneCharging(deviceId) : false
                        visible: bat >= 0
                        ChromeIcons {
                            name: "battery"
                            size: 15
                            batteryPercent: parent.bat >= 0 ? parent.bat : 100
                            batteryCharging: parent.chg
                            color: "#1F1F1F"
                        }
                        Text {
                            text: parent.bat + " %"
                            font.pixelSize: 12
                            font.weight: Font.Medium
                            color: "#444746"
                        }
                    }
                    Rectangle {
                        Layout.preferredWidth: 30; Layout.preferredHeight: 30; radius: 15
                        color: devGearMouse.containsMouse ? "#DCE2E9" : "transparent"
                        ChromeIcons { anchors.centerIn: parent; name: "settings"; size: 17; color: "#444746" }
                        MouseArea {
                            id: devGearMouse
                            anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                phoneRoot.closeRequested()
                                phoneRoot.runCommand("kdeconnect-app")
                            }
                        }
                    }
                }

                // 3 Circular Quick Actions (Localiser, SMS, Ping)
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10

                    Repeater {
                        model: [
                            { label: "Localiser", sub: "Faire sonner", icon: "phone", cmd: "kdeconnect-cli -d " + deviceId + " --ring" },
                            { label: "Messages", sub: "SMS", icon: "captions", cmd: "kdeconnect-sms &" },
                            { label: "Ping", sub: "Tester", icon: "quickshare", cmd: "kdeconnect-cli -d " + deviceId + " --ping" }
                        ]
                        delegate: ColumnLayout {
                            required property var modelData
                            Layout.fillWidth: true
                            spacing: 4

                            Rectangle {
                                Layout.alignment: Qt.AlignHCenter
                                Layout.preferredWidth: 44
                                Layout.preferredHeight: 44
                                radius: 22
                                color: actBtnMouse.containsMouse ? "#A8C7FA" : "#E6EBF1"
                                ChromeIcons { anchors.centerIn: parent; name: modelData.icon; size: 18; color: "#1F1F1F" }
                                MouseArea {
                                    id: actBtnMouse
                                    anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: phoneRoot.runCommand(modelData.cmd)
                                }
                            }
                            Text {
                                Layout.alignment: Qt.AlignHCenter
                                text: modelData.label
                                font.pixelSize: 12
                                font.weight: Font.Medium
                                color: "#1F1F1F"
                            }
                            Text {
                                Layout.alignment: Qt.AlignHCenter
                                text: modelData.sub
                                font.pixelSize: 10
                                color: "#5F6368"
                            }
                        }
                    }
                }

                // KDE Connect ChromeOS Action Cards
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 50
                    radius: 16
                    color: browseMouse.containsMouse ? "#E6EBF1" : "#F8FAFD"
                    RowLayout {
                        anchors.fill: parent; anchors.leftMargin: 14; anchors.rightMargin: 14; spacing: 10
                        ChromeIcons { name: "tote"; size: 18; color: "#0B57D0" }
                        ColumnLayout {
                            Layout.fillWidth: true; spacing: 1
                            Text { text: "Parcourir les fichiers"; font.pixelSize: 13; font.weight: Font.Medium; color: "#1F1F1F" }
                            Text { text: "Ouvrir dans Dolphin (SFTP)"; font.pixelSize: 11; color: "#5F6368" }
                        }
                        ChromeIcons { name: "forward"; size: 15; color: "#444746" }
                    }
                    MouseArea {
                        id: browseMouse
                        anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            phoneRoot.closeRequested()
                            phoneRoot.runCommand("dolphin kdeconnect://" + deviceId + "/ &")
                        }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 50
                    radius: 16
                    color: clipSendMouse.containsMouse ? "#E6EBF1" : "#F8FAFD"
                    RowLayout {
                        anchors.fill: parent; anchors.leftMargin: 14; anchors.rightMargin: 14; spacing: 10
                        ChromeIcons { name: "clipboard"; size: 18; color: "#0B57D0" }
                        ColumnLayout {
                            Layout.fillWidth: true; spacing: 1
                            Text { text: "Envoyer le presse-papiers"; font.pixelSize: 13; font.weight: Font.Medium; color: "#1F1F1F" }
                            Text { text: "Synchroniser vers le téléphone"; font.pixelSize: 11; color: "#5F6368" }
                        }
                        ChromeIcons { name: "forward"; size: 15; color: "#444746" }
                    }
                    MouseArea {
                        id: clipSendMouse
                        anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: phoneRoot.runCommand("kdeconnect-cli -d " + deviceId + " --send-clipboard")
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 50
                    radius: 16
                    color: shareFileMouse.containsMouse ? "#E6EBF1" : "#F8FAFD"
                    RowLayout {
                        anchors.fill: parent; anchors.leftMargin: 14; anchors.rightMargin: 14; spacing: 10
                        ChromeIcons { name: "quickshare"; size: 18; color: "#0B57D0" }
                        ColumnLayout {
                            Layout.fillWidth: true; spacing: 1
                            Text { text: "Partager un fichier"; font.pixelSize: 13; font.weight: Font.Medium; color: "#1F1F1F" }
                            Text { text: "Envoyer vers " + (name || "l'appareil"); font.pixelSize: 11; color: "#5F6368" }
                        }
                        ChromeIcons { name: "forward"; size: 15; color: "#444746" }
                    }
                    MouseArea {
                        id: shareFileMouse
                        anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            phoneRoot.closeRequested()
                            phoneRoot.runCommand("kdeconnect-handler &")
                        }
                    }
                }
            }
        }
    }
}
