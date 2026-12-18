pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts

import org.kde.bluezqt as BluezQt
import org.kde.networkmanager as NM
import org.kde.plasma.networkmanagement as PlasmaNM
import org.kde.plasma.private.batterymonitor as BatteryMonitor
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
        dndMenuOpen = false
    }

    property string subpage: "main" // main, network, bluetooth, audio, display, cast, focus, quickshare, vpn
    property bool powerMenuOpen: false
    property bool awakeMenuOpen: false
    property bool dndMenuOpen: false
    // NetworkManager's connections, then Cisco's client, which runs its own tunnel
    property var nmVpnConnections: []
    readonly property var vpnConnections: {
        var list = nmVpnConnections.slice()
        if (cisco.available) {
            list.push({
                name: cisco.product,
                type: "cisco",
                host: cisco.host,
                state: cisco.state,
                active: cisco.state === "connected"
            })
        }
        return list
    }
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
            nmVpnConnections = trayModel.listVpnConnections()
        }
        cisco.refresh()
    }

    Kromish.CiscoVpn { id: cisco }
    // Cisco's window connects on its own, after the password: follow it while the panel is open
    Timer {
        interval: 3000
        repeat: true
        running: qsRoot.shown && cisco.available
        onTriggered: cisco.refresh()
    }

    function ciscoSubtitle(entry) {
        var words = {
            connected: i18n("Connected"),
            disconnected: i18n("Disconnected"),
            connecting: i18n("Connecting…"),
            disconnecting: i18n("Disconnecting…")
        }
        var text = words[entry.state] || ""
        if (entry.host) text = text ? text + " · " + entry.host : entry.host
        return text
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
        if (subpage === "network") {
            wifiList.passwordFor = ""
            wifiList.scan()
        } else if (subpage === "vpn") {
            refreshVpn()
        } else if (subpage === "cast") {
            refreshCastDevices()
        }
    }

    signal closeRequested()
    signal runCommand(string cmd)

    // Back to the main page, as on a phone: a finger swiped right from the left edge of a subpage,
    // or two fingers swiped right on a touchpad
    MouseArea {
        visible: qsRoot.subpage !== "main"
        anchors.left: parent.left
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        width: 20
        z: 10
        property real pressX: 0
        onPressed: function(mouse) {
            // The pointer clicks through: only a finger swipes from the edge
            if (mouse.source === Qt.MouseEventNotSynthesized) mouse.accepted = false
            else pressX = mouse.x
        }
        onPositionChanged: function(mouse) {
            if (pressed && mouse.x - pressX > 60) qsRoot.subpage = "main"
        }
    }
    WheelHandler {
        id: backWheel
        enabled: qsRoot.subpage !== "main"
        orientation: Qt.Horizontal
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        target: null
        property real moved: 0
        onWheel: function(event) {
            var delta = event.pixelDelta.x !== 0 ? event.pixelDelta.x : event.angleDelta.x / 4
            moved += event.inverted ? delta : -delta // without natural scrolling, fingers moving right give a negative delta
            backPause.restart()
            if (moved > 120) {
                moved = 0
                qsRoot.subpage = "main"
            }
        }
    }
    Timer {
        id: backPause
        interval: 300
        onTriggered: backWheel.moved = 0 // a pause ends the gesture
    }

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

    BatteryMonitor.PowerProfilesControl { id: powerProfiles }

    function profileReason(reason) {
        if (reason === "lap-detected") return i18n("the computer is on your lap")
        if (reason === "high-operating-temperature") return i18n("the computer is too hot")
        return reason
    }

    // Dimming changes send no signal: look again while the panel is open
    Kromish.ScreenDimming { id: dimming }
    Timer {
        interval: 3000
        repeat: true
        running: qsRoot.shown && dimming.available
        onTriggered: dimming.refresh()
    }
    // The first look waits for the end of the opening: a size change during it is lost, and the panel
    // would keep its height, its bottom cut by the shelf
    Timer {
        interval: 500
        running: qsRoot.shown && dimming.available
        onTriggered: dimming.refresh()
    }

    // The KScreen output behind a screen of the brightness module, or null
    function outputFor(screen) {
        var outputs = dimming.outputs
        if (screen.internal) return outputs.find(output => output.panel) || null
        var externals = outputs.filter(output => !output.panel)
        var label = (screen.name || "").toLowerCase()
        var byModel = externals.filter(output => output.model && label.indexOf(output.model.toLowerCase()) !== -1)
        if (byModel.length === 1) return byModel[0]
        // One external screen on each side needs no model to be paired
        var externalScreens = brightness.screens.filter(s => !s.internal)
        return externals.length === 1 && externalScreens.length === 1 ? externals[0] : null
    }

    BluezQt.DevicesModel { id: btDevicesModel }

    readonly property color accentBg: Kromish.Theme.accent
    readonly property color accentFg: Kromish.Theme.accentText
    readonly property color accentPrimary: Kromish.Theme.primary

    readonly property bool wifiEnabled: nmEnabled.wirelessEnabled
    readonly property bool btPowered: BluezQt.Manager.bluetoothOperational
    readonly property var defaultSink: PulseAudio.Server.defaultSink
    readonly property real currentVolume: defaultSink ? Math.min(1.0, defaultSink.volume / 65536.0) : 0.5
    readonly property bool volumeMuted: defaultSink ? defaultSink.muted : false
    readonly property var defaultSource: PulseAudio.Server.defaultSource
    readonly property bool micMuted: defaultSource ? defaultSource.muted : false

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

            FeatureTile {
                Layout.preferredWidth: tileGrid.halfWidth
                Layout.minimumWidth: tileGrid.halfWidth
                Layout.maximumWidth: tileGrid.halfWidth
                icon: qsRoot.wifiEnabled ? "wifi" : "wifi-off"
                title: qsRoot.networkTitle
                subtitle: qsRoot.networkSubtitle
                active: qsRoot.wifiEnabled
                onToggled: nmHandler.enableWireless(!qsRoot.wifiEnabled)
                onOpened: qsRoot.subpage = "network"
            }

            RowLayout {
                Layout.preferredWidth: tileGrid.halfWidth
                Layout.minimumWidth: tileGrid.halfWidth
                Layout.maximumWidth: tileGrid.halfWidth
                Layout.preferredHeight: 60
                Layout.minimumHeight: 60
                Layout.maximumHeight: 60
                spacing: 8

                SmallTile {
                    icon: "screenshot"
                    label: i18n("Screen\ncapture")
                    onClicked: qsRoot.runCommand("spectacle -r &")
                }
                SmallTile {
                    icon: "dnd"
                    label: i18n("Do not\ndisturb")
                    active: qsRoot.doNotDisturb.active
                    onClicked: {
                        qsRoot.powerMenuOpen = qsRoot.awakeMenuOpen = false
                        if (qsRoot.doNotDisturb.active) qsRoot.doNotDisturb.clear()
                        else qsRoot.dndMenuOpen = !qsRoot.dndMenuOpen
                    }
                }
            }

            FeatureTile {
                Layout.preferredWidth: tileGrid.halfWidth
                Layout.minimumWidth: tileGrid.halfWidth
                Layout.maximumWidth: tileGrid.halfWidth
                icon: "bluetooth"
                title: "Bluetooth"
                subtitle: qsRoot.btPowered ? i18n("On") : i18n("Off")
                active: qsRoot.btPowered
                onToggled: BluezQt.Manager.bluetoothBlocked = qsRoot.btPowered
                onOpened: qsRoot.subpage = "bluetooth"
            }

            // The next tiles move up when it is hidden
            FeatureTile {
                visible: qsRoot.castAvailable
                Layout.preferredWidth: tileGrid.halfWidth
                Layout.minimumWidth: tileGrid.halfWidth
                Layout.maximumWidth: tileGrid.halfWidth
                icon: "cast"
                title: i18n("Cast screen")
                subtitle: qsRoot.castDevices.length > 0 ? i18np("%1 device", "%1 devices", qsRoot.castDevices.length) : i18n("No devices")
                wholeTileOpens: true
                onOpened: qsRoot.subpage = "cast"
            }

            FeatureTile {
                Layout.preferredWidth: tileGrid.halfWidth
                Layout.minimumWidth: tileGrid.halfWidth
                Layout.maximumWidth: tileGrid.halfWidth
                icon: "focus"
                title: i18n("Focus")
                subtitle: qsRoot.focusRunning ? i18n("%1 min left", Math.floor(qsRoot.focusSecondsLeft / 60)) : ""
                active: qsRoot.focusRunning
                wholeTileOpens: true
                onOpened: qsRoot.subpage = "focus"
            }

            FeatureTile {
                Layout.preferredWidth: tileGrid.halfWidth
                Layout.minimumWidth: tileGrid.halfWidth
                Layout.maximumWidth: tileGrid.halfWidth
                icon: "quickshare"
                title: i18n("Nearby sharing")
                subtitle: qsRoot.quickShareEnabled ? i18n("Contacts") : i18n("Off")
                active: qsRoot.quickShareEnabled
                wholeTileOpens: true
                onOpened: qsRoot.subpage = "quickshare"
            }

            // Shown only when a VPN connection exists
            FeatureTile {
                visible: qsRoot.hasVpn
                Layout.preferredWidth: tileGrid.halfWidth
                Layout.minimumWidth: tileGrid.halfWidth
                Layout.maximumWidth: tileGrid.halfWidth
                icon: "lock"
                title: "VPN"
                subtitle: qsRoot.activeVpn ? qsRoot.activeVpn.name : i18n("Disconnected")
                active: qsRoot.vpnConnected
                wholeTileOpens: true
                onOpened: qsRoot.subpage = "vpn"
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

            IconButton {
                visible: !!qsRoot.defaultSource
                icon: qsRoot.micMuted ? "mic-off" : "mic"
                active: !qsRoot.micMuted
                toolTip: qsRoot.micMuted ? i18n("Turn the microphone on") : i18n("Turn the microphone off")
                onClicked: qsRoot.defaultSource.muted = !qsRoot.defaultSource.muted
            }

            Rectangle {
                Layout.preferredWidth: Kromish.Theme.hit(28)
                Layout.preferredHeight: Kromish.Theme.hit(32)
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
                Layout.preferredWidth: Kromish.Theme.hit(28)
                Layout.preferredHeight: Kromish.Theme.hit(32)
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

        DimmedNotice {
            id: dimmedNotice
            dimming: dimming
            onRestore: dimming.restore(dimmedNotice.dimmed.map(output => output.name))
        }

        // Power profile, as power-profiles-daemon sees it: also changed elsewhere, held by apps, or degraded
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 4
            visible: powerProfiles.isPowerProfileDaemonInstalled && powerProfiles.profiles.length > 0

            RowLayout {
                Layout.fillWidth: true
                spacing: 6

                Repeater {
                    model: [
                        { id: "power-saver", label: i18n("Power saver") },
                        { id: "balanced", label: i18n("Balanced") },
                        { id: "performance", label: i18n("Performance") }
                    ].filter(profile => powerProfiles.profiles.indexOf(profile.id) !== -1)

                    delegate: Rectangle {
                        id: profileButton
                        required property var modelData
                        readonly property bool active: powerProfiles.activeProfile === modelData.id
                        // power-profiles-daemon refuses it, for instance when the computer is too hot
                        readonly property bool refused: modelData.id === "performance" && !!powerProfiles.inhibitionReason
                        Layout.fillWidth: true
                        Layout.preferredHeight: 30
                        radius: 15
                        opacity: refused ? 0.5 : 1
                        color: active ? qsRoot.accentBg : (ppMouse.containsMouse && !refused ? Kromish.Theme.controlHover : Kromish.Theme.control)

                        Text {
                            anchors.centerIn: parent
                            text: profileButton.modelData.label
                            font.pixelSize: 11
                            font.weight: profileButton.active ? Font.Medium : Font.Normal
                            color: profileButton.active ? qsRoot.accentFg : Kromish.Theme.textSecondary
                        }

                        MouseArea {
                            id: ppMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: profileButton.refused ? Qt.ArrowCursor : Qt.PointingHandCursor
                            onClicked: {
                                if (profileButton.refused || profileButton.active) return
                                powerProfiles.isSilent = true // the panel already shows it
                                powerProfiles.setProfile(profileButton.modelData.id)
                            }
                        }
                    }
                }
            }

            Text {
                Layout.fillWidth: true
                visible: text !== ""
                textFormat: Text.PlainText
                wrapMode: Text.WordWrap
                font.pixelSize: 11
                color: Kromish.Theme.textMuted
                text: {
                    // KDE gives the holds in lower case, with the name of the application looked up
                    var holds = (powerProfiles.profileHolds || []).filter(hold => hold.profile === powerProfiles.activeProfile)
                    if (holds.length > 0) return i18n("Requested by %1", holds.map(hold => hold.name || hold.reason).join(", "))
                    if (powerProfiles.activeProfile === "performance" && powerProfiles.degradationReason)
                        return i18n("Performance reduced: %1", qsRoot.profileReason(powerProfiles.degradationReason))
                    if (powerProfiles.inhibitionReason)
                        return i18n("Performance unavailable: %1", qsRoot.profileReason(powerProfiles.inhibitionReason))
                    if (powerProfiles.profileError) return i18n("The power profile could not be changed")
                    return ""
                }
            }
        }

        Item { Layout.fillHeight: true }

        ChoiceBar {
            visible: qsRoot.powerMenuOpen
            choices: {
                var list = [{ label: i18n("Lock"), run: () => sessionMgmt.lock() }]
                if (sessionMgmt.canSuspend) list.push({ label: i18n("Sleep"), run: () => sessionMgmt.suspend() })
                if (sessionMgmt.canHibernate) list.push({ label: i18n("Hibernate"), run: () => sessionMgmt.hibernate() })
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
            visible: qsRoot.dndMenuOpen
            choices: [
                { label: i18n("1 h"), minutes: 60 },
                { label: i18n("4 h"), minutes: 240 },
                { label: i18n("Until tomorrow"), minutes: -1 },
                { label: i18n("Indefinite"), minutes: 0 }
            ]
            onChosen: function(choice) {
                qsRoot.dndMenuOpen = false
                qsRoot.doNotDisturb.enableFor(choice.minutes)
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

        QQC2.ScrollView {
            Layout.fillWidth: true
            Layout.fillHeight: true
            contentWidth: availableWidth
            clip: true

            ColumnLayout {
                width: parent.width
                spacing: 12

                Card {
                    SectionLabel { text: i18n("Output") }
                    Repeater {
                        model: sinkModel
                        delegate: DeviceRow {
                            required property var model
                            device: model.PulseObject
                            fallbackName: i18n("Speaker")
                        }
                    }
                }

                Card {
                    SectionLabel { text: i18n("Input") }
                    Repeater {
                        model: sourceModel
                        delegate: DeviceRow {
                            required property var model
                            device: model.PulseObject
                            fallbackName: i18n("Microphone")
                            icon: "mic"
                            mutedIcon: "mic-off"
                        }
                    }
                }

                // Volume of each application playing sound
                Card {
                    visible: appSounds.count > 0
                    SectionLabel { text: i18n("Applications") }
                    Repeater {
                        id: appSounds
                        model: PulseAudio.SinkInputModel {}
                        delegate: AppVolume {}
                    }
                }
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

            FeatureTile {
                Layout.fillWidth: true
                Layout.preferredHeight: 68
                restColor: Kromish.Theme.card
                chevron: false
                icon: "nightlight"
                title: i18n("Night Light")
                subtitle: Brightness.NightLightInhibitor.inhibited ? i18n("Off") : i18n("On")
                active: !Brightness.NightLightInhibitor.inhibited
                onToggled: Brightness.NightLightInhibitor.toggleInhibition()
            }

            // KDE's own switch, between the light and the dark look-and-feel paired in kdeglobals
            FeatureTile {
                Layout.fillWidth: true
                Layout.preferredHeight: 68
                restColor: Kromish.Theme.card
                chevron: false
                icon: "darkmode"
                title: i18n("Dark theme")
                subtitle: Brightness.DarkModeControl.darkMode ? i18n("On") : i18n("Off")
                active: Brightness.DarkModeControl.darkMode
                onToggled: Brightness.DarkModeControl.darkMode = !Brightness.DarkModeControl.darkMode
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

                DimmedNotice {
                    readonly property var output: qsRoot.outputFor(screenRow.screen)
                    dimming: dimming
                    outputs: output ? [output] : []
                    onRestore: dimming.restore([output.name])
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

        SwitchCard {
            icon: "wifi"
            label: "Wi-Fi"
            checked: qsRoot.wifiEnabled
            onToggled: nmHandler.enableWireless(!qsRoot.wifiEnabled)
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
                    Text { Layout.fillWidth: true; text: i18n("Available networks"); font.pixelSize: 12; font.weight: Font.Medium; color: Kromish.Theme.textSecondary }
                    Rectangle {
                        Layout.preferredWidth: Kromish.Theme.hit(26); Layout.preferredHeight: Kromish.Theme.hit(26); radius: width / 2
                        color: wifiRefMouse.containsMouse ? Kromish.Theme.control : "transparent"
                        Text { anchors.centerIn: parent; text: "↻"; font.pixelSize: 13; color: Kromish.Theme.textSecondary }
                        MouseArea {
                            id: wifiRefMouse
                            anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: wifiList.scan()
                        }
                    }
                }

                Text {
                    visible: !qsRoot.wifiEnabled
                    text: i18n("Wi-Fi is off")
                    font.pixelSize: 13
                    color: Kromish.Theme.textMuted
                }

                WifiList {
                    id: wifiList
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    visible: qsRoot.wifiEnabled
                    handler: nmHandler
                }

                // Networks appear and disappear: look again while the page is open
                Timer {
                    interval: 10000
                    repeat: true
                    running: qsRoot.shown && qsRoot.subpage === "network" && qsRoot.wifiEnabled
                    onTriggered: wifiList.scan()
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

        SwitchCard {
            icon: "bluetooth"
            label: qsRoot.btPowered ? i18n("On") : i18n("Off")
            checked: qsRoot.btPowered
            onToggled: BluezQt.Manager.bluetoothBlocked = qsRoot.btPowered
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
                        Text { Layout.fillWidth: true; textFormat: Text.PlainText; text: model.Name || i18n("Device"); font.pixelSize: 13; color: Kromish.Theme.text }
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
                    Text { text: i18n("Focus"); font.pixelSize: 14; font.weight: Font.Medium; color: Kromish.Theme.text }
                    Text { text: i18n("Add a duration and a task"); font.pixelSize: 11; color: Kromish.Theme.textSecondary }
                }
                PillButton {
                    minimumWidth: 92
                    Layout.preferredHeight: 36
                    fontSize: 13
                    text: qsRoot.focusRunning ? i18n("Stop") : i18n("Start")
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
                IconButton {
                    Layout.preferredWidth: 36; Layout.preferredHeight: 36
                    icon: "down"; iconSize: 16; filled: true
                    toolTip: i18n("Shorter")
                    onClicked: if (qsRoot.focusMinutes > 5) qsRoot.focusMinutes -= 5
                }
                IconButton {
                    Layout.preferredWidth: 36; Layout.preferredHeight: 36
                    icon: "up"; iconSize: 16; filled: true
                    toolTip: i18n("Longer")
                    onClicked: if (qsRoot.focusMinutes < 120) qsRoot.focusMinutes += 5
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

                SectionLabel { text: i18n("Tasks") }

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

        SwitchCard {
            label: qsRoot.quickShareEnabled ? i18n("On") : i18n("Off")
            checked: qsRoot.quickShareEnabled
            onToggled: qsRoot.quickShareEnabled = !qsRoot.quickShareEnabled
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
                        Text { Layout.fillWidth: true; text: i18n("Visible to everyone"); font.pixelSize: 13; font.weight: Font.Medium; color: Kromish.Theme.text }
                        Text { Layout.fillWidth: true; text: i18n("For 10 minutes"); font.pixelSize: 11; color: Kromish.Theme.textSecondary }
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
                    delegate: ListRow {
                        required property var modelData
                        icon: "cast"
                        iconColor: Kromish.Theme.primary
                        title: modelData.name || i18n("Cast device")
                        subtitle: (modelData.model || "Google Cast") + " · " + (modelData.ip || "")
                        trailing: i18n("Ready")
                        selected: Boolean(qsRoot.selectedCastDevice && qsRoot.selectedCastDevice.name === modelData.name && qsRoot.selectedCastDevice.ip === modelData.ip)
                        onClicked: qsRoot.selectedCastDevice = modelData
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

                        PillButton {
                            text: i18n("Open VLC")
                            onClicked: {
                                qsRoot.runCommand("vlc")
                                qsRoot.closeRequested()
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
                    delegate: ListRow {
                        required property var modelData
                        icon: "lock"
                        iconColor: modelData.active ? Kromish.Theme.primary : Kromish.Theme.textSecondary
                        title: modelData.name || "VPN"
                        readonly property bool isCisco: modelData.type === "cisco"
                        // Cisco's tunnel can be stopped while it is still being set up
                        readonly property bool stoppable: modelData.active || (isCisco && modelData.state === "connecting")
                        subtitle: isCisco ? qsRoot.ciscoSubtitle(modelData)
                                          : (modelData.active ? i18n("Connected") : i18n("Disconnected")) + " (" + (modelData.type || "vpn") + ")"
                        subtitleColor: modelData.active ? Kromish.Theme.primary : Kromish.Theme.textMuted
                        trailing: isCisco && modelData.state === "disconnecting" ? "" : (stoppable ? i18n("Disconnect") : i18n("Connect"))
                        trailingColor: stoppable ? Kromish.Theme.danger : Kromish.Theme.primary
                        selected: modelData.active
                        onClicked: {
                            if (isCisco) {
                                if (modelData.state === "disconnecting") return
                                if (stoppable) {
                                    cisco.disconnectTunnel()
                                } else {
                                    // Cisco's own window asks for the password
                                    cisco.openClient()
                                    qsRoot.closeRequested()
                                }
                                return
                            }
                            if (qsRoot.trayModel && qsRoot.trayModel.toggleVpn) {
                                qsRoot.trayModel.toggleVpn(modelData.name, !modelData.active, modelData.type)
                                vpnRefreshTimer.restart()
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
