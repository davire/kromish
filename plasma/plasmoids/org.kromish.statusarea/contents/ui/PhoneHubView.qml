pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts

import org.kde.kdeconnect as KDEConnect
import org.kde.kirigami as Kirigami

import org.kromish.tray as Kromish

Item {
    id: phoneRoot

    required property var trayModel
    property bool shown: false
    signal closeRequested()
    signal runCommand(string cmd)
    property int connRev: 0
    property int filesRev: 0

    function iconForFile(name) {
        var ext = String(name || "").split(".").pop().toLowerCase()
        var map = {
            "pdf": "application-pdf",
            "zip": "package-x-generic", "tar": "package-x-generic", "gz": "package-x-generic", "7z": "package-x-generic",
            "odt": "application-vnd.oasis.opendocument.text", "doc": "application-vnd.oasis.opendocument.text", "docx": "application-vnd.oasis.opendocument.text",
            "ods": "application-vnd.oasis.opendocument.spreadsheet", "xls": "application-vnd.oasis.opendocument.spreadsheet", "xlsx": "application-vnd.oasis.opendocument.spreadsheet",
            "txt": "text-plain", "md": "text-plain", "csv": "text-plain", "json": "text-plain",
            "mp3": "audio-x-generic", "ogg": "audio-x-generic", "flac": "audio-x-generic", "wav": "audio-x-generic",
            "mp4": "video-x-generic", "mkv": "video-x-generic", "webm": "video-x-generic"
        }
        return map[ext] || "text-x-generic"
    }

    Kromish.ThumbnailRegistrar { id: thumbRegistrar }

    Kromish.PhoneHelper {
        id: phoneHelper
        onConnectivityUpdated: phoneRoot.connRev++
        onRecentFilesUpdated: phoneRoot.filesRev++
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
                text: i18n("Connect your phone")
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
                id: devCol
                required property string name
                required property string deviceId
                width: ListView.view.width
                spacing: 12
                Component.onCompleted: {
                    phoneHelper.refreshConnectivity(deviceId)
                    if (phoneRoot.shown) phoneHelper.refreshRecentFiles(deviceId)
                }
                Connections {
                    target: phoneRoot
                    function onShownChanged() {
                        if (phoneRoot.shown) {
                            phoneHelper.refreshConnectivity(devCol.deviceId)
                            phoneHelper.refreshRecentFiles(devCol.deviceId)
                        }
                    }
                }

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

                // 6 Round Quick Actions (Locate, SMS, Ping, Clipboard, Files, Share)
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 4

                    Repeater {
                        model: [
                            { label: i18n("Locate"), icon: "phone", kind: "cmd", cmd: "kdeconnect-cli -d " + devCol.deviceId + " --ring" },
                            { label: i18n("SMS"), icon: "captions", kind: "cmd", cmd: "kdeconnect-sms &" },
                            { label: i18n("Ping"), icon: "quickshare", kind: "cmd", cmd: "kdeconnect-cli -d " + devCol.deviceId + " --ping" },
                            { label: i18n("Clipboard"), icon: "clipboard", kind: "clipboard", cmd: "" },
                            { label: i18n("Files"), icon: "tote", kind: "browse", cmd: "dolphin kdeconnect://" + devCol.deviceId + "/ &" },
                            { label: i18n("Share"), icon: "up", kind: "share", cmd: "kdeconnect-handler &" }
                        ]
                        delegate: ColumnLayout {
                            required property var modelData
                            Layout.fillWidth: true
                            spacing: 4

                            Rectangle {
                                Layout.alignment: Qt.AlignHCenter
                                Layout.preferredWidth: 38
                                Layout.preferredHeight: 38
                                radius: 19
                                color: actBtnMouse.containsMouse ? Kromish.Theme.accent : Kromish.Theme.control
                                ChromeIcons {
                                    anchors.centerIn: parent
                                    name: modelData.icon
                                    size: 16
                                    color: actBtnMouse.containsMouse ? Kromish.Theme.accentText : Kromish.Theme.text
                                }
                                MouseArea {
                                    id: actBtnMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        if (modelData.kind === "clipboard") {
                                            phoneHelper.sendClipboard(devCol.deviceId)
                                        } else {
                                            if (modelData.kind === "browse" || modelData.kind === "share") {
                                                phoneRoot.closeRequested()
                                            }
                                            phoneRoot.runCommand(modelData.cmd)
                                        }
                                    }
                                }
                            }
                            Text {
                                Layout.fillWidth: true
                                horizontalAlignment: Text.AlignHCenter
                                elide: Text.ElideRight
                                text: modelData.label
                                font.pixelSize: 10
                                font.weight: Font.Medium
                                color: Kromish.Theme.textSecondary
                            }
                        }
                    }
                }

                // Recent photos & downloads via SFTP (auto-mounted, failure-aware)
                ColumnLayout {
                    id: recentCol
                    Layout.fillWidth: true
                    spacing: 8
                    readonly property string sftpSt: { void phoneRoot.filesRev; return phoneHelper.sftpState(devCol.deviceId) }
                    readonly property string sftpErr: { void phoneRoot.filesRev; return phoneHelper.sftpError(devCol.deviceId) }
                    readonly property var files: { void phoneRoot.filesRev; return phoneHelper.recentFiles(devCol.deviceId) }
                    readonly property bool refreshing: { void phoneRoot.filesRev; return phoneHelper.isRefreshing(devCol.deviceId) }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6

                        Text {
                            Layout.fillWidth: true
                            text: i18n("Recent on phone")
                            font.pixelSize: 12
                            font.weight: Font.Medium
                            color: Kromish.Theme.textSecondary
                        }

                        Kirigami.Icon {
                            visible: recentCol.sftpSt === "unavailable" && recentCol.files.length > 0
                            Layout.preferredWidth: 14
                            Layout.preferredHeight: 14
                            source: "dialog-warning"
                            isMask: true
                            color: Kromish.Theme.attention
                        }

                        Rectangle {
                            Layout.preferredWidth: Kromish.Theme.hit(24)
                            Layout.preferredHeight: Kromish.Theme.hit(24)
                            radius: width / 2
                            color: refreshMouse.containsMouse ? Kromish.Theme.controlHover : "transparent"
                            Kirigami.Icon {
                                id: refreshIcon
                                anchors.centerIn: parent
                                width: 14
                                height: 14
                                source: "view-refresh"
                                isMask: true
                                color: Kromish.Theme.textSecondary
                                // Turns while the phone is read, then ends its turn rather than jump back
                                RotationAnimator on rotation {
                                    id: refreshSpin
                                    from: 0
                                    to: 360
                                    duration: 900
                                    loops: Animation.Infinite
                                    running: recentCol.refreshing
                                    onRunningChanged: if (!running && refreshIcon.rotation !== 0) refreshSettle.start()
                                }
                                RotationAnimator {
                                    id: refreshSettle
                                    target: refreshIcon
                                    to: 360
                                    duration: 250
                                    onFinished: refreshIcon.rotation = 0
                                }
                            }
                            MouseArea {
                                id: refreshMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: phoneHelper.refreshRecentFiles(devCol.deviceId, true)
                            }
                        }
                    }

                    // Mounting / Unavailable / Empty fallback card (hidden while cached items are shown)
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 56
                        radius: 14
                        visible: parent.files.length === 0
                        color: Kromish.Theme.card

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 12
                            anchors.rightMargin: 12
                            spacing: 8

                            Kirigami.Icon {
                                Layout.preferredWidth: 18
                                Layout.preferredHeight: 18
                                source: recentCol.sftpSt === "unavailable" ? "dialog-warning" : "folder-pictures"
                                isMask: true
                                color: recentCol.sftpSt === "unavailable" ? Kromish.Theme.attention : Kromish.Theme.textMuted
                            }

                            Text {
                                Layout.fillWidth: true
                                elide: Text.ElideRight
                                font.pixelSize: 12
                                color: Kromish.Theme.textMuted
                                text: {
                                    var st = recentCol.sftpSt
                                    if (st === "mounting") return i18n("Mounting phone storage…")
                                    if (st === "unavailable") return recentCol.sftpErr || i18n("Phone storage unavailable")
                                    if (st === "ready") return i18n("No recent photos or downloads")
                                    return i18n("Checking phone storage…")
                                }
                            }

                            Rectangle {
                                visible: recentCol.sftpSt === "unavailable"
                                Layout.preferredWidth: retryText.implicitWidth + 16
                                Layout.preferredHeight: 26
                                radius: 13
                                color: retryMouse.containsMouse ? Kromish.Theme.controlHover : Kromish.Theme.control
                                Text {
                                    id: retryText
                                    anchors.centerIn: parent
                                    text: i18n("Retry")
                                    font.pixelSize: 11
                                    font.weight: Font.Medium
                                    color: Kromish.Theme.text
                                }
                                MouseArea {
                                    id: retryMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: phoneHelper.refreshRecentFiles(devCol.deviceId, true)
                                }
                            }
                        }
                    }

                    // Horizontal preview strip (stale-while-revalidate: stays visible while refreshing or offline)
                    ListView {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 94
                        visible: parent.files.length > 0
                        orientation: ListView.Horizontal
                        spacing: 8
                        clip: true
                        model: parent.files

                        delegate: Rectangle {
                            id: fileCard
                            required property var modelData
                            width: 78
                            height: 92
                            radius: 12
                            color: fileMouse.containsMouse ? Kromish.Theme.controlHover : Kromish.Theme.card

                            MouseArea {
                                id: fileMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    Qt.openUrlExternally(fileCard.modelData.url)
                                    phoneRoot.closeRequested()
                                }
                            }

                            ColumnLayout {
                                anchors.fill: parent
                                anchors.margins: 5
                                spacing: 4

                                Rectangle {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 60
                                    radius: 8
                                    clip: true
                                    color: Kromish.Theme.control

                                    Image {
                                        anchors.fill: parent
                                        visible: Boolean(fileCard.modelData.isImage)
                                        source: {
                                            if (!fileCard.modelData.isImage) return ""
                                            if (fileCard.modelData.thumbUrl) return fileCard.modelData.thumbUrl
                                            return thumbRegistrar.ready
                                                ? ("image://kromishthumb/" + encodeURIComponent(fileCard.modelData.url))
                                                : ""
                                        }
                                        asynchronous: true
                                        fillMode: Image.PreserveAspectCrop
                                        sourceSize: Qt.size(156, 120)
                                    }

                                    Kirigami.Icon {
                                        anchors.centerIn: parent
                                        width: 24
                                        height: 24
                                        visible: !fileCard.modelData.isImage
                                        source: phoneRoot.iconForFile(fileCard.modelData.name)
                                    }
                                }

                                Text {
                                    Layout.fillWidth: true
                                    textFormat: Text.PlainText
                                    text: fileCard.modelData.name || ""
                                    elide: Text.ElideMiddle
                                    horizontalAlignment: Text.AlignHCenter
                                    font.pixelSize: 10
                                    color: Kromish.Theme.text
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
