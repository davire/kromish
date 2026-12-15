pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts

import org.kde.plasma.private.mpris as Mpris

Item {
    id: mediaRoot

    required property var mprisModel
    signal closeRequested()

    readonly property var player: mprisModel ? mprisModel.currentPlayer : null
    readonly property bool isPlaying: player ? (player.playbackStatus === Mpris.PlaybackStatus.Playing) : false

    ColumnLayout {
        anchors.fill: parent
        spacing: 12

        // Header
        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            Text {
                Layout.fillWidth: true
                text: "Contrôles multimédias"
                font.pixelSize: 15
                font.weight: Font.Medium
                color: "#1F1F1F"
            }

            // Switch between players if multiple are active
            RowLayout {
                visible: mediaRoot.mprisModel && mediaRoot.mprisModel.rowCount() > 1
                spacing: 4

                Rectangle {
                    Layout.preferredWidth: 28; Layout.preferredHeight: 28; radius: 14
                    color: prevPlMouse.containsMouse ? "#DCE2E9" : "#E6EBF1"
                    ChromeIcons { anchors.centerIn: parent; name: "back"; size: 14; color: "#1F1F1F" }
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
                    Layout.preferredWidth: 28; Layout.preferredHeight: 28; radius: 14
                    color: nextPlMouse.containsMouse ? "#DCE2E9" : "#E6EBF1"
                    ChromeIcons { anchors.centerIn: parent; name: "forward"; size: 14; color: "#1F1F1F" }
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
        }

        // Empty state
        Text {
            visible: !mediaRoot.player
            Layout.fillWidth: true
            Layout.fillHeight: true
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            text: "Aucun média en cours de lecture"
            font.pixelSize: 13
            color: "#5F6368"
        }

        // ChromeOS Media Card
        Rectangle {
            visible: !!mediaRoot.player
            Layout.fillWidth: true
            Layout.preferredHeight: 164
            radius: 20
            color: "#F8FAFD"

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
                        color: "#D3E3FD"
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
                            color: "#041E49"
                            visible: !mediaRoot.player || !mediaRoot.player.artUrl
                        }
                    }

                    // Track + Artist + Source
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 3

                        Text {
                            Layout.fillWidth: true
                            text: mediaRoot.player ? (mediaRoot.player.track || mediaRoot.player.identity || "Média") : ""
                            font.pixelSize: 14
                            font.weight: Font.Medium
                            color: "#1F1F1F"
                            elide: Text.ElideRight
                            maximumLineCount: 1
                        }

                        Text {
                            Layout.fillWidth: true
                            text: mediaRoot.player ? (mediaRoot.player.artist || mediaRoot.player.album || mediaRoot.player.identity || "") : ""
                            font.pixelSize: 12
                            color: "#444746"
                            elide: Text.ElideRight
                            maximumLineCount: 1
                        }

                        Text {
                            Layout.fillWidth: true
                            text: mediaRoot.player ? (mediaRoot.player.identity || "") : ""
                            font.pixelSize: 11
                            color: "#0B57D0"
                            visible: text !== "" && text !== (mediaRoot.player ? mediaRoot.player.artist : "")
                            elide: Text.ElideRight
                        }
                    }

                    MouseArea {
                        Layout.preferredWidth: 28
                        Layout.preferredHeight: 28
                        cursorShape: Qt.PointingHandCursor
                        visible: mediaRoot.player ? mediaRoot.player.canRaise : false
                        onClicked: {
                            if (mediaRoot.player) mediaRoot.player.Raise()
                            mediaRoot.closeRequested()
                        }
                        ChromeIcons { anchors.centerIn: parent; name: "forward"; size: 16; color: "#444746" }
                    }
                }

                // Transport Controls Row
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 16

                    Item { Layout.fillWidth: true }

                    Rectangle {
                        Layout.preferredWidth: 38; Layout.preferredHeight: 38; radius: 19
                        color: prevMouse.containsMouse ? "#DCE2E9" : "transparent"
                        opacity: (mediaRoot.player && mediaRoot.player.canGoPrevious) ? 1.0 : 0.35
                        ChromeIcons { anchors.centerIn: parent; name: "prev"; size: 18; color: "#1F1F1F" }
                        MouseArea {
                            id: prevMouse
                            anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            enabled: mediaRoot.player ? mediaRoot.player.canGoPrevious : false
                            onClicked: if (mediaRoot.player) mediaRoot.player.Previous()
                        }
                    }

                    Rectangle {
                        Layout.preferredWidth: 48; Layout.preferredHeight: 48; radius: 24
                        color: "#A8C7FA"
                        ChromeIcons {
                            anchors.centerIn: parent
                            name: mediaRoot.isPlaying ? "pause" : "play"
                            size: 20
                            color: "#041E49"
                        }
                        MouseArea {
                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                            onClicked: if (mediaRoot.player) mediaRoot.player.PlayPause()
                        }
                    }

                    Rectangle {
                        Layout.preferredWidth: 38; Layout.preferredHeight: 38; radius: 19
                        color: nextMouse.containsMouse ? "#DCE2E9" : "transparent"
                        opacity: (mediaRoot.player && mediaRoot.player.canGoNext) ? 1.0 : 0.35
                        ChromeIcons { anchors.centerIn: parent; name: "next"; size: 18; color: "#1F1F1F" }
                        MouseArea {
                            id: nextMouse
                            anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            enabled: mediaRoot.player ? mediaRoot.player.canGoNext : false
                            onClicked: if (mediaRoot.player) mediaRoot.player.Next()
                        }
                    }

                    Item { Layout.fillWidth: true }
                }
            }
        }

        Item { Layout.fillHeight: true }
    }
}
