import QtQuick
import QtQuick.Layouts

import org.kromish.tray as Kromish

// A sound device: its volume as the filled part of the row, the chosen one in the accent colour.
// A click chooses it, a click on its icon mutes it.
Rectangle {
    id: row

    required property var device // PulseAudio sink or source
    property string fallbackName: ""
    property string icon: "volume"
    property string mutedIcon: "volume-mute"
    readonly property bool chosen: device && device.default
    readonly property real ratio: device ? Math.min(1, device.volume / 65536) : 0

    Layout.fillWidth: true
    Layout.preferredHeight: 36
    radius: 18
    color: Kromish.Theme.control

    Rectangle {
        height: parent.height
        width: Math.max(36, parent.width * row.ratio)
        radius: 18
        color: row.chosen ? Kromish.Theme.accent : Kromish.Theme.inactive
    }

    MouseArea {
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        onClicked: if (row.device) row.device.default = true
    }

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: 4
        anchors.rightMargin: 10
        spacing: 4

        IconButton {
            icon: row.device && row.device.muted ? row.mutedIcon : row.icon
            iconSize: 16
            toolTip: row.device && row.device.muted ? i18n("Unmute") : i18n("Mute")
            onClicked: if (row.device) row.device.muted = !row.device.muted
        }

        Text {
            Layout.fillWidth: true
            textFormat: Text.PlainText
            text: row.device ? (row.device.description || row.fallbackName) : row.fallbackName
            font.pixelSize: 12
            font.weight: row.chosen ? Font.Medium : Font.Normal
            color: row.chosen ? Kromish.Theme.accentText : Kromish.Theme.text
            elide: Text.ElideRight
        }

        ChromeIcons {
            visible: row.chosen
            name: "check"
            size: 16
            color: Kromish.Theme.accentText
        }
    }
}
