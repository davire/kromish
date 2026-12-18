pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts

import org.kde.bluezqt as BluezQt
import org.kde.networkmanager as NM
import org.kde.plasma.networkmanagement as PlasmaNM
import org.kde.plasma.private.brightnesscontrolplugin as Brightness
import org.kde.plasma.private.sessions as Sessions
import org.kde.plasma.private.volume as PulseAudio

import org.kromish.tray as Kromish

Item {
    id: qsRoot

    required property var trayModel
    required property var doNotDisturb // DoNotDisturb
    // Whether the user sees this view; "visible" stays true when the panel closes
    property bool shown: false
    onShownChanged: {
        if (shown) return
        // Opens on the main page next time
        subpage = "main"
        powerMenuOpen = false
        awakeMenuOpen = false
    }

    property string subpage: "main" // main, network, bluetooth, audio, display, cast, focus, quickshare, vpn
    property bool powerMenuOpen: false
    property bool awakeMenuOpen: false
    property var vpnConnections: []
    readonly property bool hasVpn: vpnConnections.length > 0
    readonly property var activeVpn: {
        for (var i = 0; i < vpnConnections.length; i++) {
            if (vpnConnections[i].active) return vpnConnections[i]
        }
        return null
    }
    readonly property bool vpnConnected: activeVpn !== null
    readonly property int desiredHeight: subpage === "main" ? Math.ceil(mainCol.implicitHeight + 32) : 410
    property int focusMinutes: 25
    property bool focusRunning: false
    property bool focusSetDnd: false
    property int focusSecondsLeft: 25 * 60
    property string focusSelectedTask: ""
    property var focusTasks: [i18n("Deep work"), i18n("Reading"), i18n("Review")]
    property string quickShareMode: "contacts" // devices, contacts, hidden
    property bool quickShareVisibleAll: false
    property bool quickShareEnabled: true
    property var castDevices: []
    // Discovery needs avahi-browse: without it the tile could never list anything, so it is hidden.
    property bool castAvailable: false
    property var activeNetworks: ({ wired: "", wifi: "" })
    readonly property string networkTitle: {
        if (activeNetworks.wired && activeNetworks.wifi) return i18n("Wired + Wi-Fi")
        if (activeNetworks.wifi) return activeNetworks.wifi
        if (activeNetworks.wired) return i18n("Wired")
        return wifiEnabled ? "Wi-Fi" : i18n("Off")
    }
    readonly property string networkSubtitle: {
        if (!wifiEnabled) return i18n("Tap to enable")
        if (!activeNetworks.wired && !activeNetworks.wifi) return i18n("Not connected")
        if (nmStatus.connectivity === NM.NetworkManager.Limited || nmStatus.connectivity === NM.NetworkManager.Portal) return i18n("No internet access")
        return activeNetworks.wired && activeNetworks.wifi ? activeNetworks.wifi : i18n("Connected")
    }
    property var selectedCastDevice: null
    property int batteryPercent: 100
    property string batteryLabel: i18n("Battery full")

    function refreshVpn() {
        if (trayModel && trayModel.listVpnConnections) {
            vpnConnections = trayModel.listVpnConnections()
        }
    }

    function refreshCastDevices() {
        castAvailable = trayModel.castDiscoveryAvailable()
        castDevices = castAvailable ? trayModel.listCastDevices() : []
    }

    function refreshActiveNetworks() {
        activeNetworks = trayModel.activeNetworks()
    }

    Component.onCompleted: {
        refreshVpn()
        refreshCastDevices()
        refreshActiveNetworks()
    }
    onVisibleChanged: {
        if (!visible) return
        refreshVpn()
        refreshActiveNetworks()
        castAvailable = trayModel.castDiscoveryAvailable()
    }

    onSubpageChanged: {
        if (subpage === "network" && trayModel) {
            trayModel.refreshWifiNetworks()
        } else if (subpage === "vpn") {
            refreshVpn()
        } else if (subpage === "cast") {
            refreshCastDevices()
        }
    }

    signal closeRequested()
    signal runCommand(string cmd)

    // Backends
    PlasmaNM.EnabledConnections { id: nmEnabled }
    PlasmaNM.NetworkStatus {
        id: nmStatus
        onActiveConnectionsChanged: Qt.callLater(qsRoot.refreshActiveNetworks)
    }
    PlasmaNM.Handler { id: nmHandler }

    PulseAudio.SinkModel { id: sinkModel }
    PulseAudio.SourceModel { id: sourceModel }

    ScreenBrightness { id: brightness }

    Sessions.SessionManagement { id: sessionMgmt }

    BluezQt.DevicesModel { id: btDevicesModel }

    readonly property color accentBg: Kromish.Theme.accent
    readonly property color accentFg: Kromish.Theme.accentText
    readonly property color accentPrimary: Kromish.Theme.primary

    readonly property bool wifiEnabled: nmEnabled.wirelessEnabled
    readonly property bool btPowered: BluezQt.Manager.bluetoothOperational
    readonly property var defaultSink: PulseAudio.Server.defaultSink
    readonly property real currentVolume: defaultSink ? Math.min(1.0, defaultSink.volume / 65536.0) : 0.5
    readonly property bool volumeMuted: defaultSink ? defaultSink.muted : false

    function stopFocus() {
        focusRunning = false
        if (focusSetDnd) {
            focusSetDnd = false
            doNotDisturb.clear()
        }
    }

    Connections {
        target: qsRoot.doNotDisturb
        function onActiveChanged() {
            if (!qsRoot.doNotDisturb.active) qsRoot.focusSetDnd = false
        }
    }

    Timer {
        id: focusTimer
        interval: 1000
        repeat: true
        running: qsRoot.focusRunning
        onTriggered: {
            if (qsRoot.focusSecondsLeft > 0) {
                qsRoot.focusSecondsLeft--
            } else {
                qsRoot.stopFocus()
            }
        }
    }

    // ========================
    // MAIN QUICK SETTINGS PAGE
    // ========================
    ColumnLayout {
        id: mainCol
        anchors.fill: parent
        spacing: 12
        visible: qsRoot.subpage === "main"

        // 2-column Feature Tile Grid
        GridLayout {
            id: tileGrid
            Layout.fillWidth: true
            columns: 2
            columnSpacing: 10
            rowSpacing: 10
            readonly property int halfWidth: Math.max(165, Math.floor((qsRoot.width - 10) / 2))

            // Row 1 Left: Wi-Fi Tile
            Rectangle {
                Layout.preferredWidth: tileGrid.halfWidth
                Layout.minimumWidth: tileGrid.halfWidth
                Layout.maximumWidth: tileGrid.halfWidth
                Layout.preferredHeight: 60
                radius: 18
                color: qsRoot.wifiEnabled ? qsRoot.accentBg : Kromish.Theme.control

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 14
                    anchors.rightMargin: 12
                    spacing: 10

                    ChromeIcons {
                        name: qsRoot.wifiEnabled ? "wifi" : "wifi-off"
                        size: 20
                        color: qsRoot.wifiEnabled ? qsRoot.accentFg : Kromish.Theme.text
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 1
                        Text {
                            Layout.fillWidth: true
                            textFormat: Text.PlainText
                            text: qsRoot.networkTitle
                            font.pixelSize: 13
                            font.weight: Font.Medium
                            color: qsRoot.wifiEnabled ? qsRoot.accentFg : Kromish.Theme.text
                            elide: Text.ElideRight
                        }
                        Text {
                            Layout.fillWidth: true
                            textFormat: Text.PlainText
                            text: qsRoot.networkSubtitle
                            font.pixelSize: 11
                            color: qsRoot.wifiEnabled ? qsRoot.accentFg : Kromish.Theme.textSecondary
                            opacity: 0.85
                            elide: Text.ElideRight
                        }
                    }
                    ChromeIcons {
                        name: "forward"
                        size: 16
                        color: qsRoot.wifiEnabled ? qsRoot.accentFg : Kromish.Theme.textSecondary
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: function(mouse) {
                        if (mouse.x > width - 38) {
                            qsRoot.subpage = "network"
                        } else {
                            nmHandler.enableWireless(!qsRoot.wifiEnabled)
                        }
                    }
                }
            }

            // Row 1 Right: Split Capture d'écran + Ne pas déranger
            RowLayout {
                Layout.preferredWidth: tileGrid.halfWidth
                Layout.minimumWidth: tileGrid.halfWidth
                Layout.maximumWidth: tileGrid.halfWidth
                Layout.preferredHeight: 60
                Layout.minimumHeight: 60
                Layout.maximumHeight: 60
                spacing: 8

                // Capture d'écran
                Rectangle {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    radius: 18
                    color: capMouse.containsMouse ? Kromish.Theme.controlHover : Kromish.Theme.control

                    ColumnLayout {
                        anchors.centerIn: parent
                        width: parent.width - 8
                        spacing: 2
                        ChromeIcons {
                            Layout.alignment: Qt.AlignHCenter
                            name: "screenshot"
                            size: 18
                            color: Kromish.Theme.text
                        }
                        Text {
                            Layout.fillWidth: true
                            horizontalAlignment: Text.AlignHCenter
                            text: i18n("Screen\ncapture")
                            font.pixelSize: 10
                            lineHeight: 0.95
                            color: Kromish.Theme.text
                            elide: Text.ElideRight
                        }
                    }
                    MouseArea {
                        id: capMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            qsRoot.runCommand("spectacle -r &")
                        }
                    }
                }

                // Ne pas déranger
                Rectangle {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    radius: 18
                    color: qsRoot.doNotDisturb.active ? qsRoot.accentBg : (dndMouse.containsMouse ? Kromish.Theme.controlHover : Kromish.Theme.control)

                    ColumnLayout {
                        anchors.centerIn: parent
                        width: parent.width - 8
                        spacing: 2
                        ChromeIcons {
                            Layout.alignment: Qt.AlignHCenter
                            name: "dnd"
                            size: 18
                            color: qsRoot.doNotDisturb.active ? qsRoot.accentFg : Kromish.Theme.text
                        }
                        Text {
                            Layout.fillWidth: true
                            horizontalAlignment: Text.AlignHCenter
                            text: i18n("Do not\ndisturb")
                            font.pixelSize: 10
                            lineHeight: 0.95
                            color: qsRoot.doNotDisturb.active ? qsRoot.accentFg : Kromish.Theme.text
                            elide: Text.ElideRight
                        }
                    }
                    MouseArea {
                        id: dndMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: qsRoot.doNotDisturb.toggle()
                    }
                }
            }

            // Row 2 Left: Bluetooth Tile
            Rectangle {
                Layout.preferredWidth: tileGrid.halfWidth
                Layout.minimumWidth: tileGrid.halfWidth
                Layout.maximumWidth: tileGrid.halfWidth
                Layout.preferredHeight: 60
                radius: 18
                color: qsRoot.btPowered ? qsRoot.accentBg : Kromish.Theme.control

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 14
                    anchors.rightMargin: 12
                    spacing: 10

                    ChromeIcons {
                        name: "bluetooth"
                        size: 20
                        color: qsRoot.btPowered ? qsRoot.accentFg : Kromish.Theme.text
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 1
                        Text {
                            Layout.fillWidth: true
                            text: "Bluetooth"
                            font.pixelSize: 13
                            font.weight: Font.Medium
                            color: qsRoot.btPowered ? qsRoot.accentFg : Kromish.Theme.text
                        }
                        Text {
                            Layout.fillWidth: true
                            text: qsRoot.btPowered ? i18n("On") : i18n("Off")
                            font.pixelSize: 11
                            color: qsRoot.btPowered ? qsRoot.accentFg : Kromish.Theme.textSecondary
                            opacity: 0.85
                        }
                    }
                    ChromeIcons {
                        name: "forward"
                        size: 16
                        color: qsRoot.btPowered ? qsRoot.accentFg : Kromish.Theme.textSecondary
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: function(mouse) {
                        if (mouse.x > width - 38) {
                            qsRoot.subpage = "bluetooth"
                        } else {
                            BluezQt.Manager.bluetoothBlocked = qsRoot.btPowered
                        }
                    }
                }
            }

            // Row 2 Right: Caster l'écran (the next tiles move up when it is hidden)
            Rectangle {
                visible: qsRoot.castAvailable
                Layout.preferredWidth: tileGrid.halfWidth
                Layout.minimumWidth: tileGrid.halfWidth
                Layout.maximumWidth: tileGrid.halfWidth
                Layout.preferredHeight: 60
                radius: 18
                color: castMouse.containsMouse ? Kromish.Theme.controlHover : Kromish.Theme.control

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 14
                    anchors.rightMargin: 12
                    spacing: 10

                    ChromeIcons { name: "cast"; size: 20; color: Kromish.Theme.text }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 1
                        Text {
                            Layout.fillWidth: true
                            text: i18n("Cast screen")
                            font.pixelSize: 13
                            font.weight: Font.Medium
                            color: Kromish.Theme.text
                            elide: Text.ElideRight
                        }
                        Text {
                            Layout.fillWidth: true
                            text: qsRoot.castDevices.length > 0 ? (qsRoot.castDevices.length > 1 ? i18n("%1 devices", qsRoot.castDevices.length) : i18n("%1 device", qsRoot.castDevices.length)) : i18n("No devices")
                            font.pixelSize: 11
                            color: Kromish.Theme.textSecondary
                            elide: Text.ElideRight
                        }
                    }
                    ChromeIcons { name: "forward"; size: 16; color: Kromish.Theme.textSecondary }
                }

                MouseArea {
                    id: castMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: qsRoot.subpage = "cast"
                }
            }

            // Row 3 Left: Sans distractions
            Rectangle {
                Layout.preferredWidth: tileGrid.halfWidth
                Layout.minimumWidth: tileGrid.halfWidth
                Layout.maximumWidth: tileGrid.halfWidth
                Layout.preferredHeight: 60
                radius: 18
                color: qsRoot.focusRunning ? qsRoot.accentBg : (focusMouse.containsMouse ? Kromish.Theme.controlHover : Kromish.Theme.control)

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 14
                    anchors.rightMargin: 12
                    spacing: 10

                    ChromeIcons {
                        name: "focus"
                        size: 20
                        color: qsRoot.focusRunning ? qsRoot.accentFg : Kromish.Theme.text
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 1
                        Text {
                            Layout.fillWidth: true
                            text: i18n("Focus")
                            font.pixelSize: 13
                            font.weight: Font.Medium
                            color: qsRoot.focusRunning ? qsRoot.accentFg : Kromish.Theme.text
                            elide: Text.ElideRight
                        }
                        Text {
                            visible: qsRoot.focusRunning
                            text: i18n("%1 min left", Math.floor(qsRoot.focusSecondsLeft / 60))
                            font.pixelSize: 11
                            color: qsRoot.accentFg
                        }
                    }
                    ChromeIcons {
                        name: "forward"
                        size: 16
                        color: qsRoot.focusRunning ? qsRoot.accentFg : Kromish.Theme.textSecondary
                    }
                }

                MouseArea {
                    id: focusMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: qsRoot.subpage = "focus"
                }
            }

            // Row 3 Right: Quick Share
            Rectangle {
                Layout.preferredWidth: tileGrid.halfWidth
                Layout.minimumWidth: tileGrid.halfWidth
                Layout.maximumWidth: tileGrid.halfWidth
                Layout.preferredHeight: 60
                radius: 18
                color: qsRoot.quickShareEnabled ? qsRoot.accentBg : Kromish.Theme.control

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 14
                    anchors.rightMargin: 12
                    spacing: 10

                    ChromeIcons {
                        name: "quickshare"
                        size: 20
                        color: qsRoot.quickShareEnabled ? qsRoot.accentFg : Kromish.Theme.text
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 1
                        Text {
                            Layout.fillWidth: true
                            text: i18n("Nearby sharing")
                            font.pixelSize: 13
                            font.weight: Font.Medium
                            color: qsRoot.quickShareEnabled ? qsRoot.accentFg : Kromish.Theme.text
                        }
                        Text {
                            Layout.fillWidth: true
                            text: qsRoot.quickShareEnabled ? i18n("Contacts") : i18n("Off")
                            font.pixelSize: 11
                            color: qsRoot.quickShareEnabled ? qsRoot.accentFg : Kromish.Theme.textSecondary
                        }
                    }
                    ChromeIcons {
                        name: "forward"
                        size: 16
                        color: qsRoot.quickShareEnabled ? qsRoot.accentFg : Kromish.Theme.textSecondary
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: qsRoot.subpage = "quickshare"
                }
            }

            // Row 4 Left (Optional): VPN (shown only if NM/AnyConnect VPN is present)
            Rectangle {
                visible: qsRoot.hasVpn
                Layout.preferredWidth: tileGrid.halfWidth
                Layout.minimumWidth: tileGrid.halfWidth
                Layout.maximumWidth: tileGrid.halfWidth
                Layout.preferredHeight: 60
                radius: 18
                color: qsRoot.vpnConnected ? qsRoot.accentBg : (vpnTileMouse.containsMouse ? Kromish.Theme.controlHover : Kromish.Theme.control)

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 14
                    anchors.rightMargin: 12
                    spacing: 10

                    ChromeIcons {
                        name: "lock"
                        size: 20
                        color: qsRoot.vpnConnected ? qsRoot.accentFg : Kromish.Theme.text
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 1
                        Text {
                            Layout.fillWidth: true
                            text: "VPN"
                            font.pixelSize: 13
                            font.weight: Font.Medium
                            color: qsRoot.vpnConnected ? qsRoot.accentFg : Kromish.Theme.text
                            elide: Text.ElideRight
                        }
                        Text {
                            Layout.fillWidth: true
                            textFormat: Text.PlainText
                            text: qsRoot.activeVpn ? qsRoot.activeVpn.name : i18n("Disconnected")
                            font.pixelSize: 11
                            color: qsRoot.vpnConnected ? qsRoot.accentFg : Kromish.Theme.textSecondary
                            elide: Text.ElideRight
                        }
                    }
                    ChromeIcons {
                        name: "forward"
                        size: 16
                        color: qsRoot.vpnConnected ? qsRoot.accentFg : Kromish.Theme.textSecondary
                    }
                }

                MouseArea {
                    id: vpnTileMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: qsRoot.subpage = "vpn"
                }
            }
        }

        // Volume Slider Row
        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            MaterialSlider {
                Layout.fillWidth: true
                value: qsRoot.currentVolume
                iconName: qsRoot.volumeMuted ? "volume-mute" : "volume"
                muted: qsRoot.volumeMuted
                accentColor: qsRoot.accentBg
                accentIconColor: qsRoot.accentFg
                onIconClicked: {
                    if (qsRoot.defaultSink) qsRoot.defaultSink.muted = !qsRoot.defaultSink.muted
                }
                onMoved: function(newVal) {
                    if (qsRoot.defaultSink) {
                        qsRoot.defaultSink.muted = false
                        qsRoot.defaultSink.volume = Math.round(newVal * 65536)
                    }
                }
            }

            Rectangle {
                Layout.preferredWidth: 28
                Layout.preferredHeight: 32
                radius: 14
                color: audioMoreMouse.containsMouse ? Kromish.Theme.controlHover : "transparent"
                ChromeIcons { anchors.centerIn: parent; name: "forward"; size: 16; color: Kromish.Theme.textSecondary }
                MouseArea {
                    id: audioMoreMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: qsRoot.subpage = "audio"
                }
            }
        }

        // Brightness Slider Row: all the screens together
        RowLayout {
            visible: brightness.available
            Layout.fillWidth: true
            spacing: 8

            MaterialSlider {
                Layout.fillWidth: true
                value: brightness.average
                iconName: "brightness"
                accentColor: qsRoot.accentBg
                accentIconColor: qsRoot.accentFg
                onGrabbed: brightness.grab()
                onMoved: function(newVal) { brightness.setAll(newVal) }
            }

            Rectangle {
                Layout.preferredWidth: 32
                Layout.preferredHeight: 32
                radius: 16
                color: nlMouse.containsMouse ? Kromish.Theme.controlHover : "transparent"
                ChromeIcons {
                    anchors.centerIn: parent
                    name: "nightlight"
                    size: 18
                    color: Brightness.NightLightInhibitor.inhibited ? Kromish.Theme.textSecondary : qsRoot.accentPrimary
                }
                MouseArea {
                    id: nlMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: Brightness.NightLightInhibitor.toggleInhibition()
                }
            }

            Rectangle {
                Layout.preferredWidth: 28
                Layout.preferredHeight: 32
                radius: 14
                color: dispMoreMouse.containsMouse ? Kromish.Theme.controlHover : "transparent"
                ChromeIcons { anchors.centerIn: parent; name: "forward"; size: 16; color: Kromish.Theme.textSecondary }
                MouseArea {
                    id: dispMoreMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: qsRoot.subpage = "display"
                }
            }
        }

        // Power Profile Selector (Économe | Équilibré | Performance)
        RowLayout {
            Layout.fillWidth: true
            spacing: 6
            visible: !!qsRoot.trayModel

            Repeater {
                model: [
                    { id: "power-saver", label: i18n("Power saver") },
                    { id: "balanced", label: i18n("Balanced") },
                    { id: "performance", label: i18n("Performance") }
                ]
                delegate: Rectangle {
                    required property var modelData
                    readonly property bool active: qsRoot.trayModel && qsRoot.trayModel.powerProfile === modelData.id
                    Layout.fillWidth: true
                    Layout.preferredHeight: 30
                    radius: 15
                    color: active ? qsRoot.accentBg : (ppMouse.containsMouse ? Kromish.Theme.controlHover : Kromish.Theme.control)

                    Text {
                        anchors.centerIn: parent
                        text: modelData.label
                        font.pixelSize: 11
                        font.weight: active ? Font.Medium : Font.Normal
                        color: active ? qsRoot.accentFg : Kromish.Theme.textSecondary
                    }

                    MouseArea {
                        id: ppMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: if (qsRoot.trayModel) qsRoot.trayModel.powerProfile = modelData.id
                    }
                }
            }
        }

        Item { Layout.fillHeight: true }

        ChoiceBar {
            visible: qsRoot.powerMenuOpen
            choices: {
                var list = [{ label: i18n("Lock"), run: () => sessionMgmt.lock() }]
                if (sessionMgmt.canSuspend) list.push({ label: i18n("Sleep"), run: () => sessionMgmt.suspend() })
                list.push({ label: i18n("Sign out"), run: () => sessionMgmt.requestLogout() })
                list.push({ label: i18n("Restart"), run: () => sessionMgmt.requestReboot() })
                list.push({ label: i18n("Shut down"), run: () => sessionMgmt.requestShutdown() })
                return list
            }
            onChosen: function(choice) {
                qsRoot.powerMenuOpen = false
                choice.run()
            }
        }

        ChoiceBar {
            visible: qsRoot.awakeMenuOpen
            choices: [
                { label: i18n("1 h"), minutes: 60 },
                { label: i18n("2 h"), minutes: 120 },
                { label: i18n("4 h"), minutes: 240 },
                { label: i18n("Indefinite"), minutes: 0 }
            ]
            onChosen: function(choice) {
                qsRoot.awakeMenuOpen = false
                qsRoot.trayModel.keepAwake(choice.minutes)
            }
        }

        // Bottom Footer Bar
        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            Rectangle {
                Layout.preferredWidth: 52
                Layout.preferredHeight: 32
                radius: 16
                color: pwrMouse.containsMouse || qsRoot.powerMenuOpen ? Kromish.Theme.controlHover : Kromish.Theme.control

                RowLayout {
                    anchors.centerIn: parent
                    spacing: 4
                    ChromeIcons { name: "power"; size: 16; color: Kromish.Theme.text }
                    ChromeIcons { name: "down"; size: 12; color: Kromish.Theme.textSecondary }
                }
                MouseArea {
                    id: pwrMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        qsRoot.awakeMenuOpen = false
                        qsRoot.powerMenuOpen = !qsRoot.powerMenuOpen
                    }
                }
            }

            // Keep Awake / Inhibit Screen Lock Pill
            Rectangle {
                Layout.preferredWidth: caffLbl.implicitWidth + 32
                Layout.preferredHeight: 32
                radius: 16
                color: (qsRoot.trayModel && qsRoot.trayModel.screenLockInhibited) ? qsRoot.accentBg : (caffMouse.containsMouse ? Kromish.Theme.controlHover : Kromish.Theme.control)

                RowLayout {
                    anchors.centerIn: parent
                    spacing: 5
                    ChromeIcons {
                        name: "caffeine"
                        size: 15
                        color: (qsRoot.trayModel && qsRoot.trayModel.screenLockInhibited) ? qsRoot.accentFg : Kromish.Theme.text
                    }
                    Text {
                        id: caffLbl
                        text: (qsRoot.trayModel && qsRoot.trayModel.screenLockInhibited) ? (isNaN(qsRoot.trayModel.screenLockUntil) ? i18n("Screen unlocked") : i18n("Until %1", Qt.formatTime(qsRoot.trayModel.screenLockUntil, "HH:mm"))) : i18n("Keep awake")
                        font.pixelSize: 11
                        font.weight: Font.Medium
                        color: (qsRoot.trayModel && qsRoot.trayModel.screenLockInhibited) ? qsRoot.accentFg : Kromish.Theme.textSecondary
                    }
                }

                MouseArea {
                    id: caffMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        qsRoot.powerMenuOpen = false
                        if (qsRoot.trayModel.screenLockInhibited) qsRoot.trayModel.screenLockInhibited = false
                        else qsRoot.awakeMenuOpen = !qsRoot.awakeMenuOpen
                    }
                }
            }

            Item { Layout.fillWidth: true }

            Text {
                text: qsRoot.batteryLabel
                font.pixelSize: 12
                color: Kromish.Theme.textSecondary
            }

            Rectangle {
                Layout.preferredWidth: 32
                Layout.preferredHeight: 32
                radius: 16
                color: mainGearMouse.containsMouse ? Kromish.Theme.controlHover : "transparent"
                ChromeIcons { anchors.centerIn: parent; name: "settings"; size: 18; color: Kromish.Theme.text }
                MouseArea {
                    id: mainGearMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        qsRoot.closeRequested()
                        qsRoot.runCommand("systemsettings")
                    }
                }
            }
        }
    }

    // ========================
    // SUBPAGE: AUDIO
    // ========================
    ColumnLayout {
        anchors.fill: parent
        spacing: 12
        visible: qsRoot.subpage === "audio"

        SubpageHeader {
            title: i18n("Audio")
            onBackClicked: qsRoot.subpage = "main"
            onSettingsClicked: {
                qsRoot.closeRequested()
                qsRoot.runCommand("systemsettings kcm_pulseaudio")
            }
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            radius: 18
            color: Kromish.Theme.card
            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 16
                spacing: 10

                Text { text: i18n("Output"); font.pixelSize: 12; font.weight: Font.Medium; color: Kromish.Theme.textSecondary }
                ListView {
                    Layout.fillWidth: true
                    Layout.preferredHeight: Math.min(110, contentHeight)
                    clip: true
                    spacing: 6
                    model: sinkModel
                    delegate: Rectangle {
                        required property var model
                        readonly property bool isDefault: Boolean(qsRoot.defaultSink && model.PulseObject === qsRoot.defaultSink)
                        readonly property real volRatio: model.PulseObject ? Math.min(1.0, model.PulseObject.volume / 65536.0) : 0.5
                        width: ListView.view.width
                        height: 36
                        radius: 18
                        color: Kromish.Theme.control

                        Rectangle {
                            height: parent.height
                            width: Math.max(36, parent.width * volRatio)
                            radius: 18
                            color: isDefault ? qsRoot.accentBg : Kromish.Theme.inactive
                        }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 12
                            anchors.rightMargin: 10
                            spacing: 8
                            ChromeIcons {
                                name: (model.PulseObject && model.PulseObject.muted) ? "volume-mute" : "volume"
                                size: 16
                                color: isDefault ? qsRoot.accentFg : Kromish.Theme.text
                            }
                            Text {
                                Layout.fillWidth: true
                                textFormat: Text.PlainText
                                text: model.Description || i18n("Speaker")
                                font.pixelSize: 12
                                font.weight: isDefault ? Font.Medium : Font.Normal
                                color: isDefault ? qsRoot.accentFg : Kromish.Theme.text
                                elide: Text.ElideRight
                            }
                            ChromeIcons {
                                visible: isDefault
                                name: "check"
                                size: 16
                                color: qsRoot.accentFg
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: if (model.PulseObject) model.PulseObject.default = true
                        }
                    }
                }

                Text { text: i18n("Input"); font.pixelSize: 12; font.weight: Font.Medium; color: Kromish.Theme.textSecondary }
                ListView {
                    Layout.fillWidth: true
                    Layout.preferredHeight: Math.min(110, contentHeight)
                    clip: true
                    spacing: 6
                    model: sourceModel
                    delegate: Rectangle {
                        required property var model
                        readonly property bool isDefault: Boolean(PulseAudio.Server.defaultSource && model.PulseObject === PulseAudio.Server.defaultSource)
                        readonly property real volRatio: model.PulseObject ? Math.min(1.0, model.PulseObject.volume / 65536.0) : 0.4
                        width: ListView.view.width
                        height: 36
                        radius: 18
                        color: Kromish.Theme.control

                        Rectangle {
                            height: parent.height
                            width: Math.max(36, parent.width * volRatio)
                            radius: 18
                            color: isDefault ? qsRoot.accentBg : Kromish.Theme.inactive
                        }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 12
                            anchors.rightMargin: 10
                            spacing: 8
                            ChromeIcons {
                                name: (model.PulseObject && model.PulseObject.muted) ? "volume-mute" : "volume"
                                size: 16
                                color: isDefault ? qsRoot.accentFg : Kromish.Theme.text
                            }
                            Text {
                                Layout.fillWidth: true
                                textFormat: Text.PlainText
                                text: model.Description || i18n("Microphone")
                                font.pixelSize: 12
                                font.weight: isDefault ? Font.Medium : Font.Normal
                                color: isDefault ? qsRoot.accentFg : Kromish.Theme.text
                                elide: Text.ElideRight
                            }
                            ChromeIcons {
                                visible: isDefault
                                name: "check"
                                size: 16
                                color: qsRoot.accentFg
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: if (model.PulseObject) model.PulseObject.default = true
                        }
                    }
                }
                Item { Layout.fillHeight: true }
            }
        }
    }

    // ========================
    // SUBPAGE: ÉCRAN (DISPLAY)
    // ========================
    ColumnLayout {
        anchors.fill: parent
        spacing: 12
        visible: qsRoot.subpage === "display"

        SubpageHeader {
            title: i18n("Display")
            onBackClicked: qsRoot.subpage = "main"
            onSettingsClicked: {
                qsRoot.closeRequested()
                qsRoot.runCommand("systemsettings kcm_kscreen")
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 10

            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 68
                radius: 18
                color: !Brightness.NightLightInhibitor.inhibited ? qsRoot.accentBg : Kromish.Theme.card
                RowLayout {
                    anchors.fill: parent
                    anchors.margins: 14
                    spacing: 10
                    ChromeIcons { name: "nightlight"; size: 20; color: !Brightness.NightLightInhibitor.inhibited ? qsRoot.accentFg : Kromish.Theme.text }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 1
                        Text { text: i18n("Night Light"); font.pixelSize: 13; font.weight: Font.Medium; color: !Brightness.NightLightInhibitor.inhibited ? qsRoot.accentFg : Kromish.Theme.text; elide: Text.ElideRight; Layout.fillWidth: true }
                        Text { text: Brightness.NightLightInhibitor.inhibited ? i18n("Off") : i18n("On"); font.pixelSize: 11; color: !Brightness.NightLightInhibitor.inhibited ? qsRoot.accentFg : Kromish.Theme.textSecondary }
                    }
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: Brightness.NightLightInhibitor.toggleInhibition()
                }
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 68
                radius: 18
                color: Brightness.DarkModeControl.darkMode ? qsRoot.accentBg : Kromish.Theme.card
                RowLayout {
                    anchors.fill: parent
                    anchors.margins: 14
                    spacing: 10
                    ChromeIcons { name: "darkmode"; size: 20; color: Brightness.DarkModeControl.darkMode ? qsRoot.accentFg : Kromish.Theme.text }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 1
                        Text { text: i18n("Dark theme"); font.pixelSize: 13; font.weight: Font.Medium; color: Brightness.DarkModeControl.darkMode ? qsRoot.accentFg : Kromish.Theme.text; elide: Text.ElideRight; Layout.fillWidth: true }
                        Text { text: Brightness.DarkModeControl.darkMode ? i18n("On") : i18n("Off"); font.pixelSize: 11; color: Brightness.DarkModeControl.darkMode ? qsRoot.accentFg : Kromish.Theme.textSecondary }
                    }
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        var toDark = !Brightness.DarkModeControl.darkMode
                        var scheme = toDark ? "KromishDark" : "KromishLight"
                        var theme = toDark ? "Kromish-Dark" : "Kromish-Light"
                        qsRoot.runCommand("plasma-apply-colorscheme " + scheme + " && plasma-apply-desktoptheme " + theme)
                    }
                }
            }
        }

        // One slider per screen
        Repeater {
            model: brightness.screens.length // a number: the sliders survive a change of value, so a drag goes on
            delegate: ColumnLayout {
                id: screenRow
                required property int index
                readonly property var screen: brightness.screens[index] || { label: "", ratio: 0 }
                Layout.fillWidth: true
                spacing: 4

                Text {
                    Layout.fillWidth: true
                    text: screenRow.screen.label
                    textFormat: Text.PlainText
                    font.pixelSize: 12
                    color: Kromish.Theme.textSecondary
                    elide: Text.ElideRight
                }

                MaterialSlider {
                    Layout.fillWidth: true
                    value: screenRow.screen.ratio
                    iconName: "brightness"
                    accentColor: qsRoot.accentBg
                    accentIconColor: qsRoot.accentFg
                    onMoved: function(ratio) { brightness.set(screenRow.screen, ratio) }
                }
            }
        }

        Item { Layout.fillHeight: true }
    }

    // ========================
    // SUBPAGE: RÉSEAU (WIFI)
    // ========================
    ColumnLayout {
        anchors.fill: parent
        spacing: 12
        visible: qsRoot.subpage === "network"

        SubpageHeader {
            title: i18n("Network")
            onBackClicked: qsRoot.subpage = "main"
            onSettingsClicked: {
                qsRoot.closeRequested()
                qsRoot.runCommand("systemsettings kcm_networkmanagement")
            }
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 54
            radius: 18
            color: Kromish.Theme.card
            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 16
                anchors.rightMargin: 16
                spacing: 12
                ChromeIcons { name: "wifi"; size: 20; color: Kromish.Theme.text }
                Text { Layout.fillWidth: true; text: "Wi-Fi"; font.pixelSize: 14; font.weight: Font.Medium; color: Kromish.Theme.text }
                PillSwitch {
                    checked: qsRoot.wifiEnabled
                    onToggled: nmHandler.enableWireless(!qsRoot.wifiEnabled)
                }
            }
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            radius: 18
            color: Kromish.Theme.card

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 14
                spacing: 8

                RowLayout {
                    Layout.fillWidth: true
                    Text { Layout.fillWidth: true; text: qsRoot.trayModel.wifiScanning ? i18n("Scanning networks…") : i18n("Available networks"); font.pixelSize: 12; font.weight: Font.Medium; color: Kromish.Theme.textSecondary }
                    Rectangle {
                        Layout.preferredWidth: 26; Layout.preferredHeight: 26; radius: 13
                        color: wifiRefMouse.containsMouse ? Kromish.Theme.control : "transparent"
                        Text { anchors.centerIn: parent; text: "↻"; font.pixelSize: 13; color: Kromish.Theme.textSecondary }
                        MouseArea {
                            id: wifiRefMouse
                            anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: qsRoot.trayModel.refreshWifiNetworks()
                        }
                    }
                }

                Text {
                    visible: !qsRoot.wifiEnabled
                    text: i18n("Wi-Fi is off")
                    font.pixelSize: 13
                    color: Kromish.Theme.textMuted
                }

                ListView {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    visible: qsRoot.wifiEnabled
                    clip: true
                    spacing: 4
                    model: qsRoot.trayModel.wifiNetworks

                    delegate: Rectangle {
                        required property var modelData
                        width: ListView.view.width
                        height: 44
                        radius: 12
                        color: wifiRowMouse.containsMouse ? Kromish.Theme.control : "transparent"

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 8
                            anchors.rightMargin: 8
                            spacing: 10
                            ChromeIcons {
                                name: "wifi"
                                size: 18
                                color: modelData.active ? qsRoot.accentPrimary : Kromish.Theme.text
                            }
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 1
                                Text {
                                    Layout.fillWidth: true
                                    textFormat: Text.PlainText
                                    text: modelData.ssid
                                    font.pixelSize: 13
                                    font.weight: modelData.active ? Font.Medium : Font.Normal
                                    color: Kromish.Theme.text
                                    elide: Text.ElideRight
                                }
                                Text {
                                    text: modelData.active ? i18n("Connected") : (modelData.secured ? i18n("Secured • %1%", modelData.signal) : modelData.signal + "%")
                                    font.pixelSize: 11
                                    color: modelData.active ? Kromish.Theme.success : Kromish.Theme.textMuted
                                }
                            }
                            Text {
                                visible: modelData.secured
                                text: "🔒"
                                font.pixelSize: 11
                                color: Kromish.Theme.textMuted
                            }
                        }

                        MouseArea {
                            id: wifiRowMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (!modelData.active && qsRoot.trayModel) {
                                    qsRoot.trayModel.connectWifi(modelData.ssid)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // ========================
    // SUBPAGE: BLUETOOTH
    // ========================
    ColumnLayout {
        anchors.fill: parent
        spacing: 12
        visible: qsRoot.subpage === "bluetooth"

        SubpageHeader {
            title: "Bluetooth"
            onBackClicked: qsRoot.subpage = "main"
            onSettingsClicked: {
                qsRoot.closeRequested()
                qsRoot.runCommand("systemsettings kcm_bluetooth")
            }
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 54
            radius: 18
            color: Kromish.Theme.card
            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 16
                anchors.rightMargin: 16
                spacing: 12
                ChromeIcons { name: "bluetooth"; size: 20; color: Kromish.Theme.text }
                Text { Layout.fillWidth: true; text: qsRoot.btPowered ? i18n("On") : i18n("Off"); font.pixelSize: 14; font.weight: Font.Medium; color: Kromish.Theme.text }
                PillSwitch {
                    checked: qsRoot.btPowered
                    onToggled: BluezQt.Manager.bluetoothBlocked = qsRoot.btPowered
                }
            }
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            radius: 18
            color: Kromish.Theme.card
            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 16
                spacing: 10
                Text {
                    text: i18n("+  Pair new device")
                    font.pixelSize: 13
                    font.weight: Font.Medium
                    color: qsRoot.accentPrimary
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            qsRoot.closeRequested()
                            qsRoot.runCommand("bluedevil-wizard")
                        }
                    }
                }
                ListView {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    model: btDevicesModel
                    delegate: RowLayout {
                        required property var model
                        width: ListView.view.width
                        height: 36
                        spacing: 10
                        ChromeIcons { name: "bluetooth"; size: 16; color: model.Connected ? qsRoot.accentPrimary : Kromish.Theme.textSecondary }
                        Text { Layout.fillWidth: true; textFormat: Text.PlainText; text: model.Name || "Appareil"; font.pixelSize: 13; color: Kromish.Theme.text }
                        Text { text: model.Connected ? i18n("Connected") : ""; font.pixelSize: 11; color: Kromish.Theme.success }
                    }
                }
            }
        }
    }

    // ========================
    // SUBPAGE: SANS DISTRACTIONS
    // ========================
    ColumnLayout {
        anchors.fill: parent
        spacing: 12
        visible: qsRoot.subpage === "focus"

        SubpageHeader {
            title: i18n("Focus")
            showSettings: false
            onBackClicked: qsRoot.subpage = "main"
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 68
            radius: 18
            color: Kromish.Theme.card
            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 16
                anchors.rightMargin: 16
                spacing: 12
                ChromeIcons { name: "focus"; size: 22; color: Kromish.Theme.text }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2
                    Text { text: "Sans distractions"; font.pixelSize: 14; font.weight: Font.Medium; color: Kromish.Theme.text }
                    Text { text: i18n("Add a duration and a task"); font.pixelSize: 11; color: Kromish.Theme.textSecondary }
                }
                Rectangle {
                    Layout.preferredWidth: 92
                    Layout.preferredHeight: 36
                    radius: 18
                    color: qsRoot.accentPrimary
                    Text {
                        anchors.centerIn: parent
                        text: qsRoot.focusRunning ? i18n("Stop") : i18n("Start")
                        font.pixelSize: 13
                        font.weight: Font.Medium
                        color: Kromish.Theme.primaryText
                    }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (!qsRoot.focusRunning) {
                                qsRoot.focusSecondsLeft = qsRoot.focusMinutes * 60
                                qsRoot.focusRunning = true
                                if (!qsRoot.doNotDisturb.active) {
                                    qsRoot.focusSetDnd = true
                                    qsRoot.doNotDisturb.setUntil(new Date(Date.now() + qsRoot.focusMinutes * 60000))
                                }
                            } else {
                                qsRoot.stopFocus()
                            }
                        }
                    }
                }
            }
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 84
            radius: 18
            color: Kromish.Theme.card
            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 16
                anchors.rightMargin: 16
                spacing: 8
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2
                    Text { text: i18n("Timer"); font.pixelSize: 12; color: Kromish.Theme.textSecondary }
                    Text {
                        text: qsRoot.focusRunning
                              ? Math.floor(qsRoot.focusSecondsLeft / 60) + ":" + String(qsRoot.focusSecondsLeft % 60).padStart(2, "0")
                              : i18n("%1 minutes", qsRoot.focusMinutes)
                        font.pixelSize: 20
                        font.weight: Font.Medium
                        color: Kromish.Theme.text
                    }
                    Text {
                        text: {
                            var endMs = Date.now() + (qsRoot.focusRunning ? qsRoot.focusSecondsLeft * 1000 : qsRoot.focusMinutes * 60000)
                            return i18n("Until %1", Qt.formatTime(new Date(endMs), "HH:mm"))
                        }
                        font.pixelSize: 11
                        color: Kromish.Theme.textMuted
                    }
                }
                Rectangle {
                    Layout.preferredWidth: 36; Layout.preferredHeight: 36; radius: 18; color: Kromish.Theme.control
                    ChromeIcons { anchors.centerIn: parent; name: "down"; size: 16; color: Kromish.Theme.text }
                    MouseArea {
                        anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                        onClicked: if (qsRoot.focusMinutes > 5) qsRoot.focusMinutes -= 5
                    }
                }
                Rectangle {
                    Layout.preferredWidth: 36; Layout.preferredHeight: 36; radius: 18; color: Kromish.Theme.control
                    ChromeIcons { anchors.centerIn: parent; name: "up"; size: 16; color: Kromish.Theme.text }
                    MouseArea {
                        anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                        onClicked: if (qsRoot.focusMinutes < 120) qsRoot.focusMinutes += 5
                    }
                }
            }
        }

        // Tasks card
        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            radius: 18
            color: Kromish.Theme.card
            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 14
                spacing: 8

                Text { text: "Tâches"; font.pixelSize: 12; font.weight: Font.Medium; color: Kromish.Theme.textSecondary }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 34
                    radius: 17
                    color: Kromish.Theme.field
                    border.width: 1
                    border.color: Kromish.Theme.outline

                    TextInput {
                        id: focusTaskInput
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 12
                        font.pixelSize: 12
                        color: Kromish.Theme.text
                        verticalAlignment: TextInput.AlignVCenter
                        onAccepted: {
                            var t = text.trim()
                            if (t) {
                                var list = qsRoot.focusTasks.slice()
                                if (list.indexOf(t) === -1) list.unshift(t)
                                qsRoot.focusTasks = list
                                qsRoot.focusSelectedTask = t
                                text = ""
                            }
                        }
                        Text {
                            anchors.fill: parent
                            verticalAlignment: Text.AlignVCenter
                            text: i18n("What would you like to focus on?")
                            font.pixelSize: 11
                            color: Kromish.Theme.textMuted
                            visible: !focusTaskInput.text
                            elide: Text.ElideRight
                        }
                    }
                }

                Flow {
                    Layout.fillWidth: true
                    spacing: 6
                    Repeater {
                        model: qsRoot.focusTasks
                        delegate: Rectangle {
                            required property string modelData
                            readonly property bool selected: qsRoot.focusSelectedTask === modelData
                            width: taskChipLbl.implicitWidth + 20
                            height: 28
                            radius: 14
                            color: selected ? qsRoot.accentBg : Kromish.Theme.control
                            Text {
                                id: taskChipLbl
                                anchors.centerIn: parent
                                textFormat: Text.PlainText
                                text: modelData
                                font.pixelSize: 11
                                font.weight: Font.Medium
                                color: selected ? qsRoot.accentFg : Kromish.Theme.text
                            }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: qsRoot.focusSelectedTask = selected ? "" : modelData
                            }
                        }
                    }
                }

                Item { Layout.fillHeight: true }
            }
        }
    }

    // ========================
    // SUBPAGE: QUICK SHARE
    // ========================
    ColumnLayout {
        anchors.fill: parent
        spacing: 12
        visible: qsRoot.subpage === "quickshare"

        SubpageHeader {
            title: i18n("Nearby sharing")
            onBackClicked: qsRoot.subpage = "main"
            onSettingsClicked: {
                qsRoot.closeRequested()
                qsRoot.runCommand("kdeconnect-settings")
            }
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 54
            radius: 18
            color: Kromish.Theme.card
            RowLayout {
                anchors.fill: parent; anchors.leftMargin: 16; anchors.rightMargin: 16
                Text { Layout.fillWidth: true; text: qsRoot.quickShareEnabled ? i18n("On") : i18n("Off"); font.pixelSize: 14; color: Kromish.Theme.text }
                PillSwitch { checked: qsRoot.quickShareEnabled; onToggled: qsRoot.quickShareEnabled = !qsRoot.quickShareEnabled }
            }
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            radius: 18
            color: Kromish.Theme.card
            ColumnLayout {
                anchors.fill: parent; anchors.margins: 16; spacing: 12
                Repeater {
                    model: [
                        { id: "devices", title: i18n("Your devices"), sub: i18n("Only your own devices") },
                        { id: "contacts", title: i18n("Contacts"), sub: i18n("Only your approved contacts") },
                        { id: "hidden", title: i18n("Hidden"), sub: i18n("No one can share with you") }
                    ]
                    delegate: Item {
                        required property var modelData
                        Layout.fillWidth: true
                        Layout.preferredHeight: 42
                        RowLayout {
                            anchors.fill: parent
                            spacing: 10
                            ColumnLayout {
                                Layout.fillWidth: true; spacing: 1
                                Text { text: modelData.title; font.pixelSize: 13; font.weight: Font.Medium; color: Kromish.Theme.text }
                                Text { text: modelData.sub; font.pixelSize: 11; color: Kromish.Theme.textSecondary; elide: Text.ElideRight; Layout.fillWidth: true }
                            }
                            ChromeIcons {
                                visible: qsRoot.quickShareMode === modelData.id
                                name: "check"; size: 18; color: qsRoot.accentPrimary
                            }
                        }
                        MouseArea {
                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                            onClicked: qsRoot.quickShareMode = modelData.id
                        }
                    }
                }
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 1
                    color: Kromish.Theme.control
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10
                    ColumnLayout {
                        Layout.fillWidth: true; spacing: 1
                        Text { text: i18n("Visible to everyone"); font.pixelSize: 13; font.weight: Font.Medium; color: Kromish.Theme.text }
                        Text { text: i18n("For 10 minutes"); font.pixelSize: 11; color: Kromish.Theme.textSecondary }
                    }
                    PillSwitch {
                        checked: qsRoot.quickShareVisibleAll
                        onToggled: qsRoot.quickShareVisibleAll = !qsRoot.quickShareVisibleAll
                    }
                }
                Item { Layout.fillHeight: true }
            }
        }
    }

    // ========================
    // SUBPAGE: CASTER L'ÉCRAN
    // ========================
    ColumnLayout {
        anchors.fill: parent
        spacing: 12
        visible: qsRoot.subpage === "cast"

        SubpageHeader {
            title: i18n("Cast screen")
            showSettings: false
            onBackClicked: qsRoot.subpage = "main"
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            radius: 18
            color: Kromish.Theme.card
            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 12
                spacing: 8

                Text {
                    visible: qsRoot.castDevices.length === 0
                    text: i18n("No Cast receiver found on the local network.\nUse Chrome or Chromium to cast a tab or your screen.")
                    font.pixelSize: 13
                    color: Kromish.Theme.textSecondary
                    wrapMode: Text.WordWrap
                    Layout.fillWidth: true
                }

                ListView {
                    visible: qsRoot.castDevices.length > 0
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    spacing: 6
                    model: qsRoot.castDevices
                    delegate: Rectangle {
                        required property var modelData
                        readonly property bool isSel: Boolean(qsRoot.selectedCastDevice && qsRoot.selectedCastDevice.name === modelData.name && qsRoot.selectedCastDevice.ip === modelData.ip)
                        width: ListView.view.width
                        height: 48
                        radius: 14
                        color: isSel ? Kromish.Theme.selection : (castDevMouse.containsMouse ? Kromish.Theme.control : "transparent")

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 12
                            anchors.rightMargin: 12
                            spacing: 10

                            ChromeIcons {
                                name: "cast"
                                size: 18
                                color: qsRoot.accentPrimary
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 1
                                Text {
                                    Layout.fillWidth: true
                                    textFormat: Text.PlainText
                                    text: modelData.name || "Appareil Cast"
                                    font.pixelSize: 13
                                    font.weight: Font.Medium
                                    color: Kromish.Theme.text
                                    elide: Text.ElideRight
                                }
                                Text {
                                    Layout.fillWidth: true
                                    textFormat: Text.PlainText
                                    text: (modelData.model || "Google Cast") + " · " + (modelData.ip || "")
                                    font.pixelSize: 11
                                    color: Kromish.Theme.textMuted
                                    elide: Text.ElideRight
                                }
                            }

                            Text {
                                text: i18n("Ready")
                                font.pixelSize: 11
                                font.weight: Font.Medium
                                color: qsRoot.accentPrimary
                            }
                        }

                        MouseArea {
                            id: castDevMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                qsRoot.selectedCastDevice = modelData
                            }
                        }
                    }
                }

                Rectangle {
                    visible: qsRoot.selectedCastDevice !== null
                    Layout.fillWidth: true
                    implicitHeight: castActionRow.implicitHeight + 14
                    radius: 14
                    color: Kromish.Theme.selection

                    RowLayout {
                        id: castActionRow
                        anchors.fill: parent
                        anchors.margins: 8
                        anchors.leftMargin: 12
                        anchors.rightMargin: 12
                        spacing: 8

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 1
                            Text {
                                Layout.fillWidth: true
                                textFormat: Text.PlainText
                                text: qsRoot.selectedCastDevice ? i18n("Ready for %1", qsRoot.selectedCastDevice.name) : ""
                                font.pixelSize: 12
                                font.weight: Font.Medium
                                color: qsRoot.accentFg
                                elide: Text.ElideRight
                            }
                            Text {
                                Layout.fillWidth: true
                                text: i18n("VLC → Playback → Renderer")
                                font.pixelSize: 11
                                color: Kromish.Theme.textSecondary
                                elide: Text.ElideRight
                            }
                        }

                        Rectangle {
                            Layout.preferredWidth: vlcBtnLbl.implicitWidth + 20
                            Layout.preferredHeight: 30
                            radius: 15
                            color: vlcBtnMouse.containsMouse ? Kromish.Theme.primaryHover : qsRoot.accentPrimary
                            Text {
                                id: vlcBtnLbl
                                anchors.centerIn: parent
                                text: i18n("Open VLC")
                                font.pixelSize: 12
                                font.weight: Font.Medium
                                color: Kromish.Theme.primaryText
                            }
                            MouseArea {
                                id: vlcBtnMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    qsRoot.runCommand("vlc")
                                    qsRoot.closeRequested()
                                }
                            }
                        }
                    }
                }

                Text {
                    visible: qsRoot.castDevices.length > 0 && qsRoot.selectedCastDevice === null
                    text: i18n("mDNS discovery (_googlecast._tcp) · Select a device")
                    font.pixelSize: 11
                    color: Kromish.Theme.textMuted
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                }
            }
        }
    }

    // ========================
    // SUBPAGE: VPN
    // ========================
    ColumnLayout {
        anchors.fill: parent
        spacing: 12
        visible: qsRoot.subpage === "vpn"

        SubpageHeader {
            title: "VPN"
            showSettings: true
            onBackClicked: qsRoot.subpage = "main"
            onSettingsClicked: {
                qsRoot.runCommand("systemsettings kcm_networkmanagement")
                qsRoot.closeRequested()
            }
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            radius: 18
            color: Kromish.Theme.card
            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 12
                spacing: 8

                ListView {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    spacing: 6
                    model: qsRoot.vpnConnections
                    delegate: Rectangle {
                        required property var modelData
                        width: ListView.view.width
                        height: 48
                        radius: 14
                        color: modelData.active ? Kromish.Theme.selection : (vpnRowMouse.containsMouse ? Kromish.Theme.control : "transparent")

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 12
                            anchors.rightMargin: 12
                            spacing: 10

                            ChromeIcons {
                                name: "lock"
                                size: 18
                                color: modelData.active ? qsRoot.accentPrimary : Kromish.Theme.textSecondary
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 1
                                Text {
                                    Layout.fillWidth: true
                                    textFormat: Text.PlainText
                                    text: modelData.name || "VPN"
                                    font.pixelSize: 13
                                    font.weight: Font.Medium
                                    color: Kromish.Theme.text
                                    elide: Text.ElideRight
                                }
                                Text {
                                    Layout.fillWidth: true
                                    textFormat: Text.PlainText
                                    text: (modelData.active ? i18n("Connected") : i18n("Disconnected")) + " (" + (modelData.type || "vpn") + ")"
                                    font.pixelSize: 11
                                    color: modelData.active ? qsRoot.accentPrimary : Kromish.Theme.textMuted
                                    elide: Text.ElideRight
                                }
                            }

                            Text {
                                text: modelData.active ? i18n("Disconnect") : i18n("Connect")
                                font.pixelSize: 12
                                font.weight: Font.Medium
                                color: modelData.active ? Kromish.Theme.danger : qsRoot.accentPrimary
                            }
                        }

                        MouseArea {
                            id: vpnRowMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (qsRoot.trayModel && qsRoot.trayModel.toggleVpn) {
                                    qsRoot.trayModel.toggleVpn(modelData.name, !modelData.active, modelData.type)
                                    vpnRefreshTimer.restart()
                                }
                            }
                        }
                    }
                }

                Timer {
                    id: vpnRefreshTimer
                    interval: 1500
                    repeat: false
                    onTriggered: qsRoot.refreshVpn()
                }
            }
        }
    }
}
