pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts

import org.kde.plasma.private.mpris as Mpris

import org.kromish.tray as Kromish

Item {
    id: mediaRoot

    required property var mprisModel
    property bool shown: false
    property bool mediaPinned: false
    signal togglePin()
    signal closeRequested()

    onShownChanged: {
        if (shown && player) {
            positionSec = (player.position > 0) ? player.position / 1000000.0 : 0
        }
    }

    readonly property var player: mprisModel ? mprisModel.currentPlayer : null
    readonly property bool isPlaying: player ? (player.playbackStatus === Mpris.PlaybackStatus.Playing) : false
    readonly property real lengthSec: (player && player.length > 0) ? player.length / 1000000.0 : 0
    property real positionSec: (player && player.position > 0) ? player.position / 1000000.0 : 0

    onPlayerChanged: positionSec = (player && player.position > 0) ? player.position / 1000000.0 : 0

    Timer {
        interval: 1000
        running: mediaRoot.shown && mediaRoot.isPlaying && mediaRoot.lengthSec > 0
        repeat: true
        onTriggered: {
            if (mediaRoot.player) {
                mediaRoot.positionSec = mediaRoot.player.position / 1000000.0
            }
        }
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 12

        // Header
        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            Text {
                Layout.fillWidth: true
                text: i18n("Media controls")
                font.pixelSize: 15
                font.weight: Font.Medium
                color: Kromish.Theme.text
            }

            // Switch between players if multiple are active
            RowLayout {
                visible: mediaRoot.mprisModel && mediaRoot.mprisModel.rowCount() > 1
                spacing: 4

                Rectangle {
                    Layout.preferredWidth: Kromish.Theme.hit(28); Layout.preferredHeight: Kromish.Theme.hit(28); radius: width / 2
                    color: prevPlMouse.containsMouse ? Kromish.Theme.controlHover : Kromish.Theme.control
                    ChromeIcons { anchors.centerIn: parent; name: "back"; size: 14; color: Kromish.Theme.text }
                    MouseArea {
                        id: prevPlMouse
                        anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            var c = mediaRoot.mprisModel.rowCount()
                            mediaRoot.mprisModel.currentIndex = (mediaRoot.mprisModel.currentIndex - 1 + c) % c
                        }
                    }
                }
                Rectangle {
                    Layout.preferredWidth: Kromish.Theme.hit(28); Layout.preferredHeight: Kromish.Theme.hit(28); radius: width / 2
                    color: nextPlMouse.containsMouse ? Kromish.Theme.controlHover : Kromish.Theme.control
                    ChromeIcons { anchors.centerIn: parent; name: "forward"; size: 14; color: Kromish.Theme.text }
                    MouseArea {
                        id: nextPlMouse
                        anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            var c = mediaRoot.mprisModel.rowCount()
                            mediaRoot.mprisModel.currentIndex = (mediaRoot.mprisModel.currentIndex + 1) % c
                        }
                    }
                }
            }

            // Pin button (matching PXL_20261216_115744794.jpg)
            Rectangle {
                Layout.preferredWidth: 30; Layout.preferredHeight: 30; radius: 15
                color: mediaRoot.mediaPinned ? Kromish.Theme.accent : (pinMedMouse.containsMouse ? Kromish.Theme.controlHover : Kromish.Theme.control)
                Text {
                    anchors.centerIn: parent
                    text: "📌"
                    font.pixelSize: 13
                    color: mediaRoot.mediaPinned ? Kromish.Theme.accentText : Kromish.Theme.textSecondary
                }
                MouseArea {
                    id: pinMedMouse
                    anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    onClicked: mediaRoot.togglePin()
                }
            }
        }

        // Empty state
        Text {
            visible: !mediaRoot.player
            Layout.fillWidth: true
            Layout.fillHeight: true
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            text: i18n("No media playing")
            font.pixelSize: 13
            color: Kromish.Theme.textMuted
        }

        // ChromeOS Media Card
        Rectangle {
            visible: !!mediaRoot.player
            Layout.fillWidth: true
            Layout.preferredHeight: 164
            radius: 20
            color: Kromish.Theme.card

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 14
                spacing: 12

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 12

                    // Album Art
                    Rectangle {
                        Layout.preferredWidth: 64
                        Layout.preferredHeight: 64
                        radius: 14
                        color: Kromish.Theme.selection
                        clip: true

                        Image {
                            anchors.fill: parent
                            source: mediaRoot.player ? (mediaRoot.player.artUrl || "") : ""
                            fillMode: Image.PreserveAspectCrop
                            visible: status === Image.Ready
                        }

                        ChromeIcons {
                            anchors.centerIn: parent
                            name: "music"
                            size: 26
                            color: Kromish.Theme.accentText
                            visible: !mediaRoot.player || !mediaRoot.player.artUrl
                        }
                    }

                    // Track + Artist + Source
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 3

                        Text {
                            Layout.fillWidth: true
                            textFormat: Text.PlainText
                            text: mediaRoot.player ? (mediaRoot.player.track || mediaRoot.player.identity || i18n("Media")) : ""
                            font.pixelSize: 14
                            font.weight: Font.Medium
                            color: Kromish.Theme.text
                            elide: Text.ElideRight
                            maximumLineCount: 1
                        }

                        Text {
                            Layout.fillWidth: true
                            textFormat: Text.PlainText
                            text: mediaRoot.player ? (mediaRoot.player.artist || mediaRoot.player.album || mediaRoot.player.identity || "") : ""
                            font.pixelSize: 12
                            color: Kromish.Theme.textSecondary
                            elide: Text.ElideRight
                            maximumLineCount: 1
                        }

                        Text {
                            Layout.fillWidth: true
                            textFormat: Text.PlainText
                            text: mediaRoot.player ? (mediaRoot.player.identity || "") : ""
                            font.pixelSize: 11
                            color: Kromish.Theme.primary
                            visible: text !== "" && text !== (mediaRoot.player ? mediaRoot.player.artist : "")
                            elide: Text.ElideRight
                        }
                    }

                    MouseArea {
                        Layout.preferredWidth: Kromish.Theme.hit(28)
                        Layout.preferredHeight: Kromish.Theme.hit(28)
                        cursorShape: Qt.PointingHandCursor
                        visible: mediaRoot.player ? mediaRoot.player.canRaise : false
                        onClicked: {
                            if (mediaRoot.player) mediaRoot.player.Raise()
                            mediaRoot.closeRequested()
                        }
                        ChromeIcons { anchors.centerIn: parent; name: "forward"; size: 16; color: Kromish.Theme.textSecondary }
                    }
                }

                // Transport Controls Row
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 16

                    Item { Layout.fillWidth: true }

                    Rectangle {
                        Layout.preferredWidth: 38; Layout.preferredHeight: 38; radius: 19
                        color: prevMouse.containsMouse ? Kromish.Theme.controlHover : "transparent"
                        opacity: (mediaRoot.player && mediaRoot.player.canGoPrevious) ? 1.0 : 0.35
                        ChromeIcons { anchors.centerIn: parent; name: "prev"; size: 18; color: Kromish.Theme.text }
                        MouseArea {
                            id: prevMouse
                            anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            enabled: mediaRoot.player ? mediaRoot.player.canGoPrevious : false
                            onClicked: if (mediaRoot.player) mediaRoot.player.Previous()
                        }
                    }

                    Rectangle {
                        Layout.preferredWidth: 48; Layout.preferredHeight: 48; radius: 24
                        color: Kromish.Theme.accent
                        ChromeIcons {
                            anchors.centerIn: parent
                            name: mediaRoot.isPlaying ? "pause" : "play"
                            size: 20
                            color: Kromish.Theme.accentText
                        }
                        MouseArea {
                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                            onClicked: if (mediaRoot.player) mediaRoot.player.PlayPause()
                        }
                    }

                    Rectangle {
                        Layout.preferredWidth: 38; Layout.preferredHeight: 38; radius: 19
                        color: nextMouse.containsMouse ? Kromish.Theme.controlHover : "transparent"
                        opacity: (mediaRoot.player && mediaRoot.player.canGoNext) ? 1.0 : 0.35
                        ChromeIcons { anchors.centerIn: parent; name: "next"; size: 18; color: Kromish.Theme.text }
                        MouseArea {
                            id: nextMouse
                            anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            enabled: mediaRoot.player ? mediaRoot.player.canGoNext : false
                            onClicked: if (mediaRoot.player) mediaRoot.player.Next()
                        }
                    }

                    Item { Layout.fillWidth: true }
                }

                // Progress / Seek Bar
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 4
                    radius: 2
                    color: Kromish.Theme.controlHover
                    visible: mediaRoot.lengthSec > 0

                    Rectangle {
                        height: parent.height
                        radius: 2
                        width: mediaRoot.lengthSec > 0 ? Math.min(parent.width, parent.width * (mediaRoot.positionSec / mediaRoot.lengthSec)) : 0
                        color: Kromish.Theme.primary
                    }

                    MouseArea {
                        anchors.fill: parent
                        anchors.topMargin: -6
                        anchors.bottomMargin: -6
                        cursorShape: Qt.PointingHandCursor
                        enabled: mediaRoot.player ? mediaRoot.player.canSeek : false
                        onClicked: function(mouse) {
                            if (mediaRoot.player && mediaRoot.lengthSec > 0) {
                                var targetUs = Math.round((mouse.x / width) * mediaRoot.lengthSec * 1000000)
                                mediaRoot.player.Seek(targetUs - mediaRoot.player.position)
                            }
                        }
                    }
                }
            }
        }

        Item { Layout.fillHeight: true }
    }
}
