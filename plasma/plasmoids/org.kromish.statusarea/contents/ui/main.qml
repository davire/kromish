pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import QtQuick.Window

import org.kromish.tray as Kromish
import org.kde.kirigami as Kirigami
import org.kde.layershell 1.0 as LayerShell
import org.kde.notificationmanager as NMNotifications
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.networkmanagement as PlasmaNM
import org.kde.plasma.plasma5support as P5Support
import org.kde.plasma.plasmoid
import org.kde.plasma.private.mpris as Mpris
import org.kde.plasma.private.volume as PulseAudio

PlasmoidItem {
    id: root

    preferredRepresentation: compactRepresentation

    property string activeView: "quicksettings" // quicksettings, calendar, notifications, phonehub, clipboard, tray, media, input, tote
    readonly property bool mediaPinned: Boolean(Plasmoid.configuration.mediaPinned)
    property date currentTime: new Date()
    readonly property bool isDark: Kirigami.Theme.backgroundColor.hslLightness < 0.5
    readonly property color pillBg: Kromish.Theme.pill
    readonly property color pillHoverBg: Kromish.Theme.pillHover
    readonly property color pillActiveBg: Kromish.Theme.accent
    readonly property color pillFg: Kromish.Theme.text
    readonly property color pillActiveFg: Kromish.Theme.accentText

    Binding { target: Kromish.Theme; property: "isDark"; value: root.isDark }
    Binding { target: Kromish.Theme; property: "accentSoft"; value: trayModel.accentColor }
    Binding { target: Kromish.Theme; property: "accentInk"; value: trayModel.accentTextColor }
    Binding { target: Kromish.Theme; property: "accentStrong"; value: trayModel.accentPrimaryColor }

    // Each pill has its own tooltip (PillArea)
    toolTipMainText: ""
    toolTipSubText: ""

    readonly property var shortMonths: [
        i18n("Jan"), i18n("Feb"), i18n("Mar"), i18n("Apr"), i18n("May"), i18n("Jun"),
        i18n("Jul"), i18n("Aug"), i18n("Sep"), i18n("Oct"), i18n("Nov"), i18n("Dec")
    ]

    // Counts the requests of the character search by its shortcut: the input view takes the keys at each
    property int characterSearchRequests: 0

    // Swiped up from the shelf: the view opens, and stays open if it is already
    function openView(viewName) {
        root.activeView = viewName
        root.expanded = true
    }

    function toggleView(viewName) {
        if (root.expanded && root.activeView === viewName) {
            root.expanded = false
        } else {
            root.activeView = viewName
            root.expanded = true
        }
    }

    Timer {
        id: clockTimer
        interval: Math.max(1000, (60 - new Date().getSeconds()) * 1000 - new Date().getMilliseconds() + 50)
        running: true
        repeat: false
        onTriggered: {
            root.currentTime = new Date()
            interval = Math.max(1000, (60 - root.currentTime.getSeconds()) * 1000 - root.currentTime.getMilliseconds() + 50)
            start()
        }
    }

    P5Support.DataSource {
        id: executable
        engine: "executable"
        connectedSources: []
        onNewData: function(sourceName, data) {
            disconnectSource(sourceName)
        }
    }

    P5Support.DataSource {
        id: pmSource
        engine: "powermanagement"
        connectedSources: ["Battery", "AC Adapter"]
    }

    readonly property bool hasBattery: {
        var b = pmSource.data["Battery"]
        return Boolean(b && b["Has Battery"] !== false)
    }
    readonly property int batteryPercent: {
        var b = pmSource.data["Battery"]
        return (b && b["Percent"] !== undefined) ? b["Percent"] : 100
    }
    readonly property bool batteryCharging: {
        var b = pmSource.data["Battery"]
        var ac = pmSource.data["AC Adapter"]
        var st = b ? (b["State"] || "") : ""
        return st === "Charging" || (ac && ac["Plugged in"] === true && batteryPercent < 100)
    }
    readonly property string batteryLabel: {
        var b = pmSource.data["Battery"]
        if (!b || b["Has Battery"] === false) return i18n("AC power")
        var pct = batteryPercent
        var st = b["State"] || ""
        if (st === "FullyCharged" || (pct >= 99 && !batteryCharging)) return i18n("Battery full")
        var remMs = b["Remaining msec"] || 0
        if (remMs > 60000) {
            var mins = Math.round(remMs / 60000)
            var h = Math.floor(mins / 60)
            var m = String(mins % 60).padStart(2, "0")
            return batteryCharging ? i18n("%1 % - %2:%3 until full", pct, h, m) : i18n("%1 % - %2:%3 remaining", pct, h, m)
        }
        return batteryCharging ? i18n("%1 % (charging)", pct) : i18n("%1 %", pct)
    }

    DoNotDisturb {
        id: doNotDisturb
        now: root.currentTime
    }

    NMNotifications.Notifications {
        id: notificationsModel
        showExpired: true
        showDismissed: false
        property bool initialized: false
        property int notifCount: 0
        function syncCount() { notifCount = rowCount() }
        Component.onCompleted: {
            initialized = true
            syncCount()
        }
        onRowsInserted: function(parentIdx, first, last) {
            syncCount()
            if (!initialized || !doNotDisturb.lets(data(index(first, 0), NMNotifications.Notifications.UrgencyRole))) return
            if (root.expanded && root.activeView === "notifications") return
            toastDialog.showIndex(first)
        }
        onRowsRemoved: syncCount()
        onModelReset: syncCount()
        onLayoutChanged: syncCount()
    }

    PlasmaNM.ConnectionIcon { id: connectionIcon }
    readonly property string networkIconName: {
        var icon = String(connectionIcon.connectionIcon || "")
        if (icon.indexOf("wireless") !== -1 && icon.indexOf("disconnected") === -1 && icon.indexOf("unavailable") === -1 && icon.indexOf("off") === -1) return "wifi"
        if (icon.indexOf("wired") !== -1 && icon.indexOf("disconnected") === -1 && icon.indexOf("unavailable") === -1) return "wired"
        return "wifi-off"
    }

    Kromish.TrayModel {
        id: trayModel
        darkIcons: root.isDark
        Component.onCompleted: {
            enableClipboardShortcut()
            enableStatusShortcuts()
        }
        onClipboardShortcutTriggered: root.toggleView("clipboard")
        onStatusShortcutTriggered: function(name) {
            if (name === "quick-settings") root.toggleView("quicksettings")
            else if (name === "notifications") root.toggleView("notifications")
            else if (name === "calendar") root.toggleView("calendar")
            else if (name === "characters") {
                root.toggleView("input")
                if (root.expanded) root.characterSearchRequests++
            } else if (name === "do-not-disturb") {
                if (doNotDisturb.active) doNotDisturb.clear()
                else doNotDisturb.enableFor(0)
            }
        }
    }

    Mpris.Mpris2Model { id: mprisModel }

    function changeVolume(steps) {
        var sink = PulseAudio.Server.defaultSink
        if (!sink) return
        var percent = Math.round(sink.volume / 65536 * 100)
        // Never beyond 100 %, but a higher volume set elsewhere is only lowered on request
        var step = Plasmoid.configuration.volumeStep || 5
        var wanted = steps > 0 ? Math.max(percent, Math.min(100, percent + step * steps)) : Math.max(0, percent + step * steps)
        sink.volume = Math.round(wanted / 100 * 65536)
        if (steps > 0) sink.muted = false
        trayModel.showVolume(sink.muted ? 0 : wanted)
    }

    function toggleMute() {
        var sink = PulseAudio.Server.defaultSink
        if (!sink) return
        sink.muted = !sink.muted
        var percent = Math.round(sink.volume / 65536 * 100)
        trayModel.showVolume(sink.muted ? 0 : percent)
    }

    NotificationOpener {
        id: notificationOpener
        notificationsModel: notificationsModel
        trayModel: trayModel
    }

    // ========================
    // SHELF STATUS AREA PILLS
    // ========================
    compactRepresentation: Item {
        id: compactRoot
        implicitWidth: shelfRow.implicitWidth
        implicitHeight: shelfRow.implicitHeight
        Layout.fillWidth: false
        Layout.minimumWidth: implicitWidth
        Layout.preferredWidth: implicitWidth
        Layout.maximumWidth: implicitWidth
        Layout.minimumHeight: 36

        Kromish.PanelClickWatcher {
            target: compactRoot
            active: root.expanded
            onClickedOutside: root.expanded = false
        }

        MouseArea {
            anchors.fill: parent
            z: -1
            onPressed: root.expanded = false
        }

        RowLayout {
            id: shelfRow
            anchors.fill: parent
            spacing: 6

        // Pinned Tray Items (configured via ★ in the ^ popup)
        Repeater {
            model: trayModel
            delegate: Rectangle {
                required property int index
                required property string itemId
                required property string title
                required property string tooltip
                required property string iconName
                required property string iconDataUrl
                required property string iconColorDataUrl
                required property bool alerting

                // An application asking for attention comes out of the drawer for as long as it does
                visible: alerting || (Plasmoid.configuration.pinnedTrayIds || []).indexOf(itemId || title) !== -1
                Layout.preferredWidth: 32
                Layout.preferredHeight: 32
                radius: 16
                color: pinTrayMouse.containsMouse ? root.pillHoverBg : root.pillBg

                TrayIcon {
                    anchors.centerIn: parent
                    width: 18
                    height: 18
                    itemId: parent.itemId || parent.title
                    iconName: parent.iconName
                    iconDataUrl: parent.iconDataUrl
                    iconColorDataUrl: parent.iconColorDataUrl
                    alerting: parent.alerting
                }

                PillArea {
                    id: pinTrayMouse
                    active: !root.expanded
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    mainText: title || "Application"
                    subText: tooltip || ""
                    onClicked: function(mouse) {
                        if (mouse.button === Qt.RightButton) trayModel.contextMenu(index)
                        else trayModel.activate(index)
                    }
                    onHeld: trayModel.contextMenu(index)
                }
            }
        }

        // ^ ChromeOS System Tray Drawer Pill
        Rectangle {
            Layout.preferredWidth: 32
            Layout.preferredHeight: 32
            radius: 16
            visible: trayModel.count > 0 || (root.expanded && root.activeView === "tray")
            color: (root.expanded && root.activeView === "tray") ? root.pillActiveBg : (trayPillMouse.containsMouse ? root.pillHoverBg : root.pillBg)

            Behavior on color { ColorAnimation { duration: 130 } }

            ChromeIcons {
                anchors.centerIn: parent
                name: (root.expanded && root.activeView === "tray") ? "down" : "up"
                size: 14
                color: (root.expanded && root.activeView === "tray") ? root.pillActiveFg : root.pillFg
            }

            PillArea {
                id: trayPillMouse
                active: !root.expanded
                mainText: i18n("Status tray icons")
                subText: i18n("%1 background app(s)", trayModel.count)
                onClicked: root.toggleView("tray")
                onSwipedUp: root.openView("tray")
            }
        }

        // Tote / Pinned Files Pill
        Rectangle {
            visible: Plasmoid.configuration.showTotePill || (root.expanded && root.activeView === "tote")
            Layout.preferredWidth: 34
            Layout.preferredHeight: 32
            radius: 16
            color: (root.expanded && root.activeView === "tote") ? root.pillActiveBg : (totePillMouse.containsMouse ? root.pillHoverBg : root.pillBg)

            Behavior on color { ColorAnimation { duration: 130 } }

            ChromeIcons {
                anchors.centerIn: parent
                name: "tote"
                size: 16
                color: (root.expanded && root.activeView === "tote") ? root.pillActiveFg : root.pillFg
            }

            PillArea {
                id: totePillMouse
                active: !root.expanded
                mainText: "Tote"
                subText: i18n("Recent and pinned files")
                onClicked: root.toggleView("tote")
                onSwipedUp: root.openView("tote")
            }
        }

        // Input Method Pill ("FR", "US", ...)
        Rectangle {
            Layout.preferredWidth: kbdCodeLbl.implicitWidth + 18
            Layout.preferredHeight: 32
            radius: 16
            visible: (Plasmoid.configuration.showInputPill && trayModel.keyboardLayouts.length > 0) || (root.expanded && root.activeView === "input")
            color: (root.expanded && root.activeView === "input") ? root.pillActiveBg : (kbdPillMouse.containsMouse ? root.pillHoverBg : root.pillBg)

            Behavior on color { ColorAnimation { duration: 130 } }

            Text {
                id: kbdCodeLbl
                anchors.centerIn: parent
                text: trayModel.currentLayoutCode || "FR"
                font.pixelSize: 12
                font.weight: Font.Medium
                color: (root.expanded && root.activeView === "input") ? root.pillActiveFg : root.pillFg
            }

            PillArea {
                id: kbdPillMouse
                active: !root.expanded
                mainText: i18n("Input methods")
                subText: i18n("Active layout: %1", trayModel.currentLayoutCode || "FR")
                onClicked: root.toggleView("input")
                onSwipedUp: root.openView("input")
            }
        }

        // Multimedia Pill (visible whenever a media player is active or pinned)
        Rectangle {
            Layout.preferredWidth: 34
            Layout.preferredHeight: 32
            radius: 16
            visible: (Plasmoid.configuration.showMediaPill && (root.mediaPinned || !!mprisModel.currentPlayer)) || (root.expanded && root.activeView === "media")
            color: (root.expanded && root.activeView === "media") ? root.pillActiveBg : (mediaPillMouse.containsMouse ? root.pillHoverBg : root.pillBg)

            Behavior on color { ColorAnimation { duration: 130 } }

            ChromeIcons {
                anchors.centerIn: parent
                name: (mprisModel.currentPlayer && mprisModel.currentPlayer.playbackStatus === Mpris.PlaybackStatus.Playing) ? "music" : "play"
                size: 16
                color: (root.expanded && root.activeView === "media") ? root.pillActiveFg : root.pillFg
            }

            PillArea {
                id: mediaPillMouse
                active: !root.expanded
                readonly property var player: mprisModel.currentPlayer
                mainText: player && player.track ? player.track : i18n("Media player")
                subText: player && player.artist ? player.artist : i18n("Playback controls")
                onClicked: root.toggleView("media")
                onSwipedUp: root.openView("media")
            }
        }

        // 0. Clipboard Pill
        Rectangle {
            visible: Plasmoid.configuration.showClipboardPill || (root.expanded && root.activeView === "clipboard")
            Layout.preferredWidth: 34
            Layout.preferredHeight: 32
            radius: 16
            color: (root.expanded && root.activeView === "clipboard") ? root.pillActiveBg : (clipPillMouse.containsMouse ? root.pillHoverBg : root.pillBg)

            Behavior on color { ColorAnimation { duration: 130 } }

            ChromeIcons {
                anchors.centerIn: parent
                name: "clipboard"
                size: 16
                color: (root.expanded && root.activeView === "clipboard") ? root.pillActiveFg : root.pillFg
            }

            PillArea {
                id: clipPillMouse
                active: !root.expanded
                mainText: i18n("Clipboard")
                subText: i18n("History and favorites")
                onClicked: root.toggleView("clipboard")
                onSwipedUp: root.openView("clipboard")
            }
        }

        // 1. Phone Hub Pill
        Rectangle {
            visible: Plasmoid.configuration.showPhonePill || (root.expanded && root.activeView === "phonehub")
            Layout.preferredWidth: 34
            Layout.preferredHeight: 32
            radius: 16
            color: (root.expanded && root.activeView === "phonehub") ? root.pillActiveBg : (phMouse.containsMouse ? root.pillHoverBg : root.pillBg)

            Behavior on color { ColorAnimation { duration: 130 } }

            ChromeIcons {
                anchors.centerIn: parent
                name: "phone"
                size: 16
                color: (root.expanded && root.activeView === "phonehub") ? root.pillActiveFg : root.pillFg
            }

            PillArea {
                id: phMouse
                active: !root.expanded
                mainText: i18n("Phone")
                subText: i18n("KDE Connect devices")
                onClicked: root.toggleView("phonehub")
                onSwipedUp: root.openView("phonehub")
            }
        }

        // The screen is kept on: a reminder, and the way to stop it
        Rectangle {
            Layout.preferredWidth: 34
            Layout.preferredHeight: 32
            radius: 16
            visible: trayModel.screenLockInhibited
            color: root.pillActiveBg
            opacity: awakeMouse.containsMouse ? 0.8 : 1

            ChromeIcons {
                anchors.centerIn: parent
                name: "caffeine"
                size: 17
                color: root.pillActiveFg
            }

            PillArea {
                id: awakeMouse
                active: !root.expanded
                mainText: isNaN(trayModel.screenLockUntil) ? i18n("Screen kept awake") : i18n("Screen kept awake until %1", Qt.formatTime(trayModel.screenLockUntil, "HH:mm"))
                subText: i18n("Screen lock inhibited. Click to stop")
                onClicked: trayModel.screenLockInhibited = false
            }
        }

        // Notifications are silenced: same reminder
        Rectangle {
            Layout.preferredWidth: 34
            Layout.preferredHeight: 32
            radius: 16
            visible: doNotDisturb.active
            color: root.pillActiveBg
            opacity: dndMouse.containsMouse ? 0.8 : 1

            ChromeIcons {
                anchors.centerIn: parent
                name: "dnd"
                size: 16
                color: root.pillActiveFg
            }

            PillArea {
                id: dndMouse
                active: !root.expanded
                mainText: doNotDisturb.hasEnd ? i18n("Do not disturb until %1", Qt.formatDateTime(doNotDisturb.until, doNotDisturb.until - root.currentTime > 20 * 3600 * 1000 ? "ddd HH:mm" : "HH:mm")) : i18n("Do not disturb")
                subText: i18n("Notifications go to the list without popups. Click to stop")
                onClicked: doNotDisturb.toggle()
            }
        }

        // 2. Notification Counter Pill
        Rectangle {
            id: notifPill
            Layout.preferredWidth: 32
            Layout.preferredHeight: 32
            radius: 16
            visible: notificationsModel.notifCount > 0 || (root.expanded && root.activeView === "notifications")
            color: (root.expanded && root.activeView === "notifications") ? root.pillActiveBg : (notifPillMouse.containsMouse ? root.pillHoverBg : root.pillBg)

            Behavior on color { ColorAnimation { duration: 130 } }

            Rectangle {
                anchors.centerIn: parent
                width: 18
                height: 18
                radius: 9
                color: root.pillFg
                Text {
                    anchors.centerIn: parent
                    text: notificationsModel.notifCount > 9 ? "9+" : String(notificationsModel.notifCount)
                    font.pixelSize: 10
                    font.weight: Font.Bold
                    color: Kromish.Theme.textInverse
                }
            }

            PillArea {
                id: notifPillMouse
                active: !root.expanded
                mainText: i18n("Notifications")
                subText: i18n("%1 notification(s)", notificationsModel.notifCount)
                onClicked: root.toggleView("notifications")
                onSwipedUp: root.openView("notifications")
            }
        }

        // 3. Date Pill ("15 Dec")
        Rectangle {
            Layout.preferredWidth: dateLabel.implicitWidth + 20
            Layout.preferredHeight: 32
            radius: 16
            color: (root.expanded && root.activeView === "calendar") ? root.pillActiveBg : (dateMouse.containsMouse ? root.pillHoverBg : root.pillBg)

            Behavior on color { ColorAnimation { duration: 130 } }

            Text {
                id: dateLabel
                anchors.centerIn: parent
                text: root.currentTime.getDate() + " " + root.shortMonths[root.currentTime.getMonth()]
                font.pixelSize: 12
                font.weight: Font.Medium
                color: (root.expanded && root.activeView === "calendar") ? root.pillActiveFg : root.pillFg
            }

            PillArea {
                id: dateMouse
                active: !root.expanded
                mainText: i18n("Calendar")
                subText: Qt.formatDate(root.currentTime, "dddd d MMMM yyyy")
                onClicked: root.toggleView("calendar")
                onSwipedUp: root.openView("calendar")
            }
        }

        // 4. Time + Wi-Fi + Battery Pill
        Rectangle {
            Layout.preferredWidth: sysRow.implicitWidth + 20
            Layout.preferredHeight: 32
            radius: 16
            color: (root.expanded && root.activeView === "quicksettings") ? root.pillActiveBg : (sysMouse.containsMouse ? root.pillHoverBg : root.pillBg)

            Behavior on color { ColorAnimation { duration: 130 } }

            RowLayout {
                id: sysRow
                anchors.centerIn: parent
                spacing: 6

                Text {
                    text: Qt.formatTime(root.currentTime, "HH:mm")
                    font.pixelSize: 12
                    font.weight: Font.Medium
                    color: (root.expanded && root.activeView === "quicksettings") ? root.pillActiveFg : root.pillFg
                }

                ChromeIcons {
                    name: root.networkIconName
                    size: 15
                    color: (root.expanded && root.activeView === "quicksettings") ? root.pillActiveFg : root.pillFg
                }

                Text {
                    visible: root.hasBattery && Plasmoid.configuration.showBatteryPercent
                    text: i18n("%1 %", root.batteryPercent)
                    font.pixelSize: 12
                    font.weight: Font.Medium
                    color: (root.expanded && root.activeView === "quicksettings") ? root.pillActiveFg : root.pillFg
                }

                ChromeIcons {
                    visible: root.hasBattery
                    name: "battery"
                    size: 15
                    batteryPercent: root.batteryPercent
                    batteryCharging: root.batteryCharging
                    color: (root.expanded && root.activeView === "quicksettings") ? root.pillActiveFg : root.pillFg
                }
            }

            PillArea {
                id: sysMouse
                active: !root.expanded
                acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                mainText: i18n("Quick settings")
                subText: root.batteryLabel
                onClicked: function(mouse) {
                    if (mouse.button === Qt.MiddleButton) root.toggleMute()
                    else root.toggleView("quicksettings")
                }
                onScrolled: function(steps) { root.changeVolume(steps) }
                onSwipedUp: root.openView("quicksettings")
            }
        }
        }
    }

    // ========================
    // POPUP CARD REPRESENTATION
    // ========================
    fullRepresentation: Item {
        id: popupRoot
        implicitWidth: 376
        implicitHeight: root.activeView === "quicksettings" ? qsView.desiredHeight : (root.activeView === "calendar" ? calView.desiredHeight : (root.activeView === "media" ? 250 : (root.activeView === "phonehub" ? 360 : 410)))
        Layout.minimumWidth: 360
        Layout.minimumHeight: implicitHeight
        Layout.maximumHeight: implicitHeight
        Layout.preferredWidth: 376
        Layout.preferredHeight: implicitHeight

        QuickSettingsView {
            id: qsView
            anchors.fill: parent
            anchors.margins: 14
            visible: root.activeView === "quicksettings"
            shown: root.expanded && visible
            trayModel: trayModel
            doNotDisturb: doNotDisturb
            batteryPercent: root.batteryPercent
            batteryLabel: root.batteryLabel
            onCloseRequested: root.expanded = false
            onRunCommand: function(cmd) { executable.connectSource(cmd) }
        }

        CalendarView {
            id: calView
            anchors.fill: parent
            anchors.margins: 16
            visible: root.activeView === "calendar"
            shown: root.expanded && visible
            trayModel: trayModel
        }

        NotificationsView {
            anchors.fill: parent
            anchors.margins: 14
            visible: root.activeView === "notifications"
            shown: root.expanded && visible
            notificationsModel: notificationsModel
            opener: notificationOpener
            onCloseRequested: root.expanded = false
        }

        PhoneHubView {
            anchors.fill: parent
            anchors.margins: 16
            visible: root.activeView === "phonehub"
            shown: root.expanded && visible
            trayModel: trayModel
            onCloseRequested: root.expanded = false
            onRunCommand: function(cmd) { executable.connectSource(cmd) }
        }

        ClipboardView {
            anchors.fill: parent
            anchors.margins: 14
            visible: root.activeView === "clipboard"
            shown: root.expanded && visible
            onCloseRequested: root.expanded = false
        }

        TrayView {
            anchors.fill: parent
            anchors.margins: 14
            visible: root.activeView === "tray"
            trayModel: trayModel
            onCloseRequested: root.expanded = false
        }

        MediaView {
            anchors.fill: parent
            anchors.margins: 14
            visible: root.activeView === "media"
            shown: root.expanded && visible
            mprisModel: mprisModel
            mediaPinned: root.mediaPinned
            onTogglePin: Plasmoid.configuration.mediaPinned = !root.mediaPinned
            onCloseRequested: root.expanded = false
        }

        InputMethodsView {
            anchors.fill: parent
            searchRequests: root.characterSearchRequests
            anchors.margins: 14
            visible: root.activeView === "input"
            shown: root.expanded && visible
            trayModel: trayModel
            onCloseRequested: root.expanded = false
            onRunCommand: function(cmd) { executable.connectSource(cmd) }
        }

        ToteView {
            anchors.fill: parent
            anchors.margins: 14
            visible: root.activeView === "tote"
            onCloseRequested: root.expanded = false
        }
    }

    Timer {
        id: toastHideTimer
        interval: 5000
        repeat: false
        onTriggered: if (!toastDialog.toastExpanded && !toastHover.hovered) toastDialog.visible = false
    }

    // Floating ChromeOS Notification Toast (auto-hides after 5s, LayerShell positioned above Shelf)
    Window {
        id: toastDialog
        width: 360
        height: toastCol.implicitHeight + 24
        color: "transparent"
        flags: Qt.FramelessWindowHint | Qt.WindowDoesNotAcceptFocus
        visible: false

        LayerShell.Window.anchors: LayerShell.Window.AnchorBottom | LayerShell.Window.AnchorRight
        LayerShell.Window.margins.bottom: 74
        LayerShell.Window.margins.right: 14
        LayerShell.Window.layer: LayerShell.Window.LayerOverlay
        LayerShell.Window.exclusionZone: -1
        LayerShell.Window.keyboardInteractivity: LayerShell.Window.KeyboardInteractivityNone

        property int targetIndex: 0
        property bool toastExpanded: false

        function showIndex(idx) {
            toastSwipe.back.stop()
            toastSwipe.away.stop()
            toastSwipe.shift.x = 0
            targetIndex = idx
            toastExpanded = false
            visible = true
            toastHideTimer.restart()
        }

        Rectangle {
            id: toastContainer
            anchors.fill: parent
            radius: 22
            color: Kromish.Theme.surface
            border.width: 1
            border.color: Kromish.Theme.outline
            transform: toastSwipe.shift
            opacity: toastSwipe.fade

            // Swiped sideways, by a finger, the held pointer or two fingers on a touchpad, the
            // notification goes away, as from the list
            SwipeHandler {
                id: toastSwipe
                onDismissed: {
                    toastDialog.visible = false
                    notificationsModel.close(notificationsModel.index(toastDialog.targetIndex, 0))
                }
            }
            WheelHandler {
                orientation: Qt.Horizontal
                acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                target: null
                onWheel: function(event) { toastSwipe.scrollBy(event) }
            }

            HoverHandler {
                id: toastHover
                onHoveredChanged: {
                    if (hovered) {
                        toastHideTimer.stop()
                    } else if (toastDialog.visible && !toastDialog.toastExpanded) {
                        toastHideTimer.restart()
                    }
                }
            }

            ColumnLayout {
                id: toastCol
                anchors.fill: parent
                anchors.margins: 12
                spacing: 0

                Repeater {
                    model: notificationsModel
                    delegate: RowLayout {
                        id: toastRow
                        required property int index
                        required property var model
                        readonly property var toastActions: model.actionNames || []
                        readonly property var toastActionLabels: model.actionLabels || []
                        Layout.fillWidth: true
                        visible: index === toastDialog.targetIndex
                        spacing: 12

                        HoverHandler {
                            enabled: notificationOpener.canOpen(model)
                            cursorShape: Qt.PointingHandCursor
                        }
                        // The buttons keep their own clicks
                        TapHandler {
                            onTapped: {
                                if (!notificationOpener.canOpen(model)) return
                                toastDialog.visible = false
                                notificationOpener.open(index, model)
                            }
                        }

                        Kirigami.Icon {
                            Layout.preferredWidth: 26
                            Layout.preferredHeight: 26
                            Layout.alignment: Qt.AlignTop
                            source: model.applicationIconName || "notifications"
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2

                            Text {
                                Layout.fillWidth: true
                                textFormat: Text.PlainText
                                text: i18n("%1  •  now", model.summary || model.applicationName || i18n("Notification"))
                                font.pixelSize: 13
                                font.weight: Font.Medium
                                color: Kromish.Theme.text
                                elide: Text.ElideRight
                            }

                            Text {
                                Layout.fillWidth: true
                                text: model.body || ""
                                textFormat: Text.StyledText // markup cleaned by the notification service
                                font.pixelSize: 12
                                color: Kromish.Theme.textSecondary
                                wrapMode: Text.WordWrap
                                maximumLineCount: toastDialog.toastExpanded ? 8 : 1
                                elide: Text.ElideRight
                                visible: text.length > 0
                            }

                            Flow {
                                Layout.fillWidth: true
                                spacing: 8
                                visible: toastRow.toastActions.length > 0

                                Repeater {
                                    model: toastRow.toastActions.length
                                    delegate: Rectangle {
                                        required property int index
                                        readonly property int actIdx: index
                                        width: toastActLbl.implicitWidth + 16
                                        height: 26
                                        radius: 13
                                        color: toastActMouse.containsMouse ? Kromish.Theme.hover : "transparent"
                                        Text {
                                            id: toastActLbl
                                            anchors.centerIn: parent
                                            textFormat: Text.PlainText
                                            text: (actIdx < toastRow.toastActionLabels.length && toastRow.toastActionLabels[actIdx])
                                                  ? toastRow.toastActionLabels[actIdx]
                                                  : toastRow.toastActions[actIdx]
                                            font.pixelSize: 12
                                            font.weight: Font.Medium
                                            color: Kromish.Theme.primary
                                        }
                                        MouseArea {
                                            id: toastActMouse
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                var mIdx = notificationsModel.index(toastRow.index, 0)
                                                notificationsModel.invokeAction(mIdx, toastRow.toastActions[actIdx])
                                                toastDialog.visible = false
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        Rectangle {
                            Layout.preferredWidth: Kromish.Theme.hit(26)
                            Layout.preferredHeight: Kromish.Theme.hit(26)
                            radius: width / 2
                            Layout.alignment: Qt.AlignTop
                            color: tExpMouse.containsMouse ? Kromish.Theme.controlHover : "transparent"
                            ChromeIcons {
                                anchors.centerIn: parent
                                name: toastDialog.toastExpanded ? "up" : "down"
                                size: 14
                                color: Kromish.Theme.textSecondary
                            }
                            MouseArea {
                                id: tExpMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    toastDialog.toastExpanded = !toastDialog.toastExpanded
                                    if (!toastDialog.toastExpanded) toastHideTimer.restart()
                                }
                            }
                        }

                        Rectangle {
                            Layout.preferredWidth: Kromish.Theme.hit(24)
                            Layout.preferredHeight: Kromish.Theme.hit(24)
                            radius: width / 2
                            Layout.alignment: Qt.AlignTop
                            color: tCloseMouse.containsMouse ? Kromish.Theme.controlHover : "transparent"
                            Text { anchors.centerIn: parent; text: "✕"; font.pixelSize: 11; color: Kromish.Theme.textSecondary }
                            MouseArea {
                                id: tCloseMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: toastDialog.visible = false
                            }
                        }
                    }
                }
            }
        }
    }
}
