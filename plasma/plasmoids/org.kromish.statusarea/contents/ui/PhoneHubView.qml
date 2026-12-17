pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts

import org.kde.kdeconnect as KDEConnect
import org.kde.kirigami as Kirigami

import org.kromish.tray as Kromish

Item {
    id: phoneRoot

    required property var trayModel
    signal closeRequested()
    signal runCommand(string cmd)
    property int connRev: 0

    Kromish.PhoneHelper {
        id: phoneHelper
        onConnectivityUpdated: phoneRoot.connRev++
    }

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
                    color: phGearMouse.containsMouse ? Kromish.Theme.controlHover : "transparent"
                    ChromeIcons { anchors.centerIn: parent; name: "settings"; size: 18; color: Kromish.Theme.textSecondary }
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
                    color: Kromish.Theme.accent
                }
                Rectangle {
                    anchors.centerIn: parent
                    anchors.horizontalCenterOffset: 24
                    width: 56; height: 94; radius: 10
                    color: Kromish.Theme.card
                    border.width: 2; border.color: Kromish.Theme.primary
                }
                Rectangle {
                    anchors.centerIn: parent
                    anchors.horizontalCenterOffset: -18
                    anchors.verticalCenterOffset: 10
                    width: 64; height: 42; radius: 6
                    color: Kromish.Theme.primary
                }
                Rectangle {
                    x: 112; y: 12
                    width: 20; height: 20; radius: 10
                    color: "#F9AB00"
                }
            }

            Text {
                Layout.fillWidth: true
                text: i18n("Enable Phone Hub")
                font.pixelSize: 15
                font.weight: Font.Medium
                color: Kromish.Theme.text
            }

            Text {
                Layout.fillWidth: true
                text: i18n("Connect your phone via KDE Connect to share files, receive notifications, and locate your device.")
                font.pixelSize: 12
                color: Kromish.Theme.textSecondary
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
                    color: Kromish.Theme.primary
                    Text {
                        anchors.centerIn: parent
                        text: i18n("Get started")
                        font.pixelSize: 13
                        font.weight: Font.Medium
                        color: Kromish.Theme.primaryText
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
                spacing: 10
                Component.onCompleted: phoneHelper.refreshConnectivity(deviceId)

                // Header: Device Name + Network + Battery % + Settings
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    Text {
                        Layout.fillWidth: true
                        textFormat: Text.PlainText
                        text: name || i18n("Phone")
                        font.pixelSize: 15
                        font.weight: Font.Medium
                        color: Kromish.Theme.text
                        elide: Text.ElideRight
                    }
                    RowLayout {
                        spacing: 3
                        readonly property string netType: { void phoneRoot.connRev; return phoneHelper.networkType(deviceId) }
                        readonly property string netIcon: { void phoneRoot.connRev; return phoneHelper.networkIcon(deviceId) }
                        visible: netType !== "" || netIcon !== ""
                        Kirigami.Icon {
                            Layout.preferredWidth: 15
                            Layout.preferredHeight: 15
                            visible: parent.netIcon !== ""
                            source: parent.netIcon
                        }
                        Text {
                            visible: parent.netType !== ""
                            textFormat: Text.PlainText
                            text: parent.netType
                            font.pixelSize: 12
                            font.weight: Font.Medium
                            color: Kromish.Theme.textSecondary
                        }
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
                            color: Kromish.Theme.text
                        }
                        Text {
                            text: parent.bat + " %"
                            font.pixelSize: 12
                            font.weight: Font.Medium
                            color: Kromish.Theme.textSecondary
                        }
                    }
                    Rectangle {
                        Layout.preferredWidth: 30; Layout.preferredHeight: 30; radius: 15
                        color: devGearMouse.containsMouse ? Kromish.Theme.controlHover : "transparent"
                        ChromeIcons { anchors.centerIn: parent; name: "settings"; size: 17; color: Kromish.Theme.textSecondary }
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
                            { label: i18n("Locate"), sub: i18n("Ring device"), icon: "phone", cmd: "kdeconnect-cli -d " + deviceId + " --ring" },
                            { label: i18n("Messages"), sub: i18n("SMS"), icon: "captions", cmd: "kdeconnect-sms &" },
                            { label: i18n("Ping"), sub: i18n("Test"), icon: "quickshare", cmd: "kdeconnect-cli -d " + deviceId + " --ping" }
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
                                color: actBtnMouse.containsMouse ? Kromish.Theme.accent : Kromish.Theme.control
                                ChromeIcons { anchors.centerIn: parent; name: modelData.icon; size: 18; color: actBtnMouse.containsMouse ? Kromish.Theme.accentText : Kromish.Theme.text }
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
                                color: Kromish.Theme.text
                            }
                            Text {
                                Layout.alignment: Qt.AlignHCenter
                                text: modelData.sub
                                font.pixelSize: 10
                                color: Kromish.Theme.textMuted
                            }
                        }
                    }
                }

                // KDE Connect ChromeOS Action Cards
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 50
                    radius: 16
                    color: browseMouse.containsMouse ? Kromish.Theme.control : Kromish.Theme.card
                    RowLayout {
                        anchors.fill: parent; anchors.leftMargin: 14; anchors.rightMargin: 14; spacing: 10
                        ChromeIcons { name: "tote"; size: 18; color: Kromish.Theme.primary }
                        ColumnLayout {
                            Layout.fillWidth: true; spacing: 1
                            Text { text: i18n("Browse files"); font.pixelSize: 13; font.weight: Font.Medium; color: Kromish.Theme.text }
                            Text { text: i18n("Open in Dolphin (SFTP)"); font.pixelSize: 11; color: Kromish.Theme.textMuted }
                        }
                        ChromeIcons { name: "forward"; size: 15; color: Kromish.Theme.textSecondary }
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
                    Layout.preferredHeight: 36
                    radius: 18
                    color: clipSendMouse.containsMouse ? Kromish.Theme.controlHover : Kromish.Theme.control
                    RowLayout {
                        anchors.centerIn: parent
                        spacing: 8
                        ChromeIcons { name: "clipboard"; size: 15; color: Kromish.Theme.primary }
                        Text { text: i18n("Send clipboard"); font.pixelSize: 12; font.weight: Font.Medium; color: Kromish.Theme.text }
                    }
                    MouseArea {
                        id: clipSendMouse
                        anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: phoneHelper.sendClipboard(deviceId)
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 50
                    radius: 16
                    color: shareFileMouse.containsMouse ? Kromish.Theme.control : Kromish.Theme.card
                    RowLayout {
                        anchors.fill: parent; anchors.leftMargin: 14; anchors.rightMargin: 14; spacing: 10
                        ChromeIcons { name: "quickshare"; size: 18; color: Kromish.Theme.primary }
                        ColumnLayout {
                            Layout.fillWidth: true; spacing: 1
                            Text { text: i18n("Share a file"); font.pixelSize: 13; font.weight: Font.Medium; color: Kromish.Theme.text }
                            Text { textFormat: Text.PlainText; text: i18n("Send to %1", name || i18n("device")); font.pixelSize: 11; color: Kromish.Theme.textMuted }
                        }
                        ChromeIcons { name: "forward"; size: 15; color: Kromish.Theme.textSecondary }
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
