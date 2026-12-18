pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts

import org.kde.kitemmodels as KItemModels
import org.kde.plasma.networkmanagement as PlasmaNM

import org.kromish.tray as Kromish

// Wi-Fi networks from Plasma's own network module, connected one first. A click connects or
// disconnects; an unknown secured network asks for its password in place.
ListView {
    id: wifiList

    required property var handler // PlasmaNM.Handler
    // Name of the network whose password field is open
    property string passwordFor: ""

    clip: true
    spacing: 4

    function scan() {
        handler.requestScan()
    }

    PlasmaNM.NetworkModel { id: networkModel }

    PlasmaNM.AppletProxyModel {
        id: sortedNetworks
        sourceModel: networkModel
    }

    // Wi-Fi only: wired and VPN connections have their own places
    model: KItemModels.KSortFilterProxyModel {
        sourceModel: sortedNetworks
        filterRoleName: "Type"
        filterRowCallback: function(row, parent) {
            return sourceModel.data(sourceModel.index(row, 0, parent), filterRole) === PlasmaNM.Enums.Wireless
        }
    }

    delegate: ColumnLayout {
        id: row

        required property var model

        readonly property bool connected: model.ConnectionState === PlasmaNM.Enums.Activated
        readonly property bool connecting: model.ConnectionState === PlasmaNM.Enums.Activating
        readonly property bool secured: model.SecurityType > PlasmaNM.Enums.NoneSecurity
        // A password typed here is enough for these; the others (enterprise) need the settings
        readonly property bool simplePassword: [PlasmaNM.Enums.StaticWep, PlasmaNM.Enums.WpaPsk,
            PlasmaNM.Enums.Wpa2Psk, PlasmaNM.Enums.SAE].indexOf(model.SecurityType) !== -1
        readonly property bool known: Boolean(model.Uuid)
        readonly property bool passwordOpen: wifiList.passwordFor === model.ItemUniqueName

        width: ListView.view.width
        spacing: 4

        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 44
            radius: 12
            color: rowMouse.containsMouse ? Kromish.Theme.control : "transparent"

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 8
                anchors.rightMargin: 8
                spacing: 10

                ChromeIcons {
                    name: "wifi"
                    size: 18
                    color: row.connected ? Kromish.Theme.primary : Kromish.Theme.text
                    opacity: row.model.Signal > 0 || row.connected ? 1 : 0.4
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 1

                    Text {
                        Layout.fillWidth: true
                        textFormat: Text.PlainText
                        text: row.model.ItemUniqueName
                        font.pixelSize: 13
                        font.weight: row.connected ? Font.Medium : Font.Normal
                        color: Kromish.Theme.text
                        elide: Text.ElideRight
                    }

                    Text {
                        Layout.fillWidth: true
                        textFormat: Text.PlainText
                        text: {
                            if (row.connected) return i18n("Connected")
                            if (row.connecting) return i18n("Connecting…")
                            if (row.model.ConnectionState === PlasmaNM.Enums.Deactivating) return i18n("Disconnecting…")
                            if (row.model.Signal <= 0) return row.known ? i18n("Saved · out of range") : ""
                            return row.secured ? i18n("Secured · %1%", row.model.Signal) : i18n("Open · %1%", row.model.Signal)
                        }
                        font.pixelSize: 11
                        color: row.connected ? Kromish.Theme.success : Kromish.Theme.textMuted
                        elide: Text.ElideRight
                    }
                }

                ChromeIcons {
                    visible: row.secured && !row.connected
                    name: "lock"
                    size: 14
                    color: Kromish.Theme.textMuted
                }
            }

            MouseArea {
                id: rowMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    var m = row.model
                    if (row.connected || row.connecting) {
                        wifiList.handler.deactivateConnection(m.ConnectionPath, m.DevicePath)
                    } else if (row.known) {
                        wifiList.handler.activateConnection(m.ConnectionPath, m.DevicePath, m.SpecificPath)
                    } else if (row.simplePassword) {
                        wifiList.passwordFor = row.passwordOpen ? "" : m.ItemUniqueName
                    } else if (!row.secured) {
                        wifiList.handler.addAndActivateConnection(m.DevicePath, m.SpecificPath)
                    } else {
                        // Enterprise networks need a certificate or an identity: the settings ask for them
                        Qt.openUrlExternally("systemsettings://kcm_networkmanagement")
                    }
                }
            }
        }

        // Password of an unknown network, typed in place
        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: 36
            Layout.bottomMargin: 4
            visible: row.passwordOpen
            spacing: 6

            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 34
                radius: 17
                color: Kromish.Theme.field
                border.width: 1
                border.color: password.activeFocus ? Kromish.Theme.primary : Kromish.Theme.outline

                TextInput {
                    id: password
                    anchors.fill: parent
                    anchors.leftMargin: 14
                    anchors.rightMargin: 14
                    verticalAlignment: TextInput.AlignVCenter
                    echoMode: TextInput.Password
                    font.pixelSize: 13
                    color: Kromish.Theme.text
                    clip: true
                    onVisibleChanged: if (visible) forceActiveFocus()
                    onAccepted: connectButton.connect()
                    Keys.onEscapePressed: wifiList.passwordFor = ""

                    Text {
                        anchors.fill: parent
                        verticalAlignment: Text.AlignVCenter
                        text: i18n("Password")
                        font.pixelSize: 13
                        color: Kromish.Theme.textMuted
                        visible: !password.text
                    }
                }
            }

            Rectangle {
                id: connectButton
                // WPA needs at least 8 characters; WEP keys are shorter
                readonly property bool ready: password.text.length >= 8 || (row.model.SecurityType === PlasmaNM.Enums.StaticWep && password.text.length > 0)

                function connect() {
                    if (!ready) return
                    wifiList.handler.addAndActivateConnection(row.model.DevicePath, row.model.SpecificPath, password.text)
                    password.text = ""
                    wifiList.passwordFor = ""
                }

                Layout.preferredWidth: connectLabel.implicitWidth + 24
                Layout.preferredHeight: 34
                radius: 17
                color: ready ? Kromish.Theme.primary : Kromish.Theme.control
                opacity: ready ? 1 : 0.6

                Text {
                    id: connectLabel
                    anchors.centerIn: parent
                    text: i18n("Connect")
                    font.pixelSize: 12
                    font.weight: Font.Medium
                    color: connectButton.ready ? Kromish.Theme.primaryText : Kromish.Theme.textMuted
                }

                MouseArea {
                    anchors.fill: parent
                    cursorShape: connectButton.ready ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onClicked: connectButton.connect()
                }
            }
        }
    }
}
