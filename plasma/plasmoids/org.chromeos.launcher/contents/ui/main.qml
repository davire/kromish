pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts

import org.kde.kirigami as Kirigami
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.plasmoid
import org.kde.plasma.private.kicker as Kicker

PlasmoidItem {
    id: root

    preferredRepresentation: compactRepresentation

    Kicker.RootModel {
        id: rootModel
        autoPopulate: true
        showAllApps: true
        showAllAppsCategorized: false
        showRecentApps: false
        showRecentDocs: false
        showPowerSession: false
        showFavoritesPlaceholder: false
    }

    readonly property var appsModel: rootModel.count > 0 ? rootModel.modelForRow(0) : null

    Kicker.RecentUsageModel {
        id: recentDocsModel
        shownItems: Kicker.RecentUsageModel.OnlyDocs
    }

    Kicker.RunnerModel {
        id: runnerModel
    }

    // Circular ChromeOS Launcher Button on the Shelf
    compactRepresentation: Item {
        id: compactRoot
        implicitWidth: 40
        implicitHeight: 40
        Layout.minimumWidth: 40
        Layout.minimumHeight: 40

        Rectangle {
            anchors.centerIn: parent
            width: 34
            height: 34
            radius: 17
            color: root.expanded ? "#A8C7FA" : (compactMouse.containsMouse ? "#D0D7E0" : "#E1E6EC")
            border.width: 1
            border.color: root.expanded ? "#8AB4F8" : "#FFFFFF88"

            Behavior on color {
                ColorAnimation { duration: 140 }
            }

            // Outer ring
            Rectangle {
                anchors.centerIn: parent
                width: 18
                height: 18
                radius: 9
                color: "transparent"
                border.width: 2
                border.color: root.expanded ? "#041E49" : "#444746"
            }

            // Inner dot
            Rectangle {
                anchors.centerIn: parent
                width: 6
                height: 6
                radius: 3
                color: root.expanded ? "#041E49" : "#444746"
            }
        }

        MouseArea {
            id: compactMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.expanded = !root.expanded
        }
    }

    // ChromeOS Launcher Card Popup
    fullRepresentation: Item {
        id: fullRoot
        implicitWidth: 540
        implicitHeight: 620
        Layout.minimumWidth: 500
        Layout.minimumHeight: 540
        Layout.preferredWidth: 540
        Layout.preferredHeight: 620

        property string searchText: ""
        property bool recentExpanded: true

        onVisibleChanged: {
            if (visible) {
                searchField.text = ""
                searchField.forceActiveFocus()
            }
        }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 18
            spacing: 14

            // Top Google-style Pill Search Bar
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 44
                radius: 22
                color: "#FFFFFF"
                border.width: 1
                border.color: searchField.activeFocus ? "#A8C7FA" : "#DDE3EA"

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 14
                    anchors.rightMargin: 14
                    spacing: 10

                    // Multicolor G badge
                    Canvas {
                        Layout.preferredWidth: 20
                        Layout.preferredHeight: 20
                        onPaint: {
                            var ctx = getContext("2d")
                            ctx.reset()
                            ctx.lineWidth = 3.2
                            ctx.lineCap = "butt"
                            var cx = 10, cy = 10, r = 7.5
                            // Blue arc
                            ctx.beginPath()
                            ctx.strokeStyle = "#4285F4"
                            ctx.arc(cx, cy, r, -0.1, 0.95)
                            ctx.stroke()
                            // Green arc
                            ctx.beginPath()
                            ctx.strokeStyle = "#34A853"
                            ctx.arc(cx, cy, r, 0.95, 2.35)
                            ctx.stroke()
                            // Yellow arc
                            ctx.beginPath()
                            ctx.strokeStyle = "#FBBC05"
                            ctx.arc(cx, cy, r, 2.35, 3.65)
                            ctx.stroke()
                            // Red arc
                            ctx.beginPath()
                            ctx.strokeStyle = "#EA4335"
                            ctx.arc(cx, cy, r, 3.65, 5.55)
                            ctx.stroke()
                            // Horizontal bar
                            ctx.fillStyle = "#4285F4"
                            ctx.fillRect(10, 8.6, 8.5, 2.8)
                        }
                    }

                    TextInput {
                        id: searchField
                        Layout.fillWidth: true
                        font.pixelSize: 14
                        color: "#1F1F1F"
                        clip: true
                        verticalAlignment: TextInput.AlignVCenter
                        onTextChanged: {
                            fullRoot.searchText = text.trim()
                            runnerModel.query = fullRoot.searchText
                        }

                        Text {
                            anchors.fill: parent
                            verticalAlignment: Text.AlignVCenter
                            text: "Rechercher dans vos images, fichiers, applis, etc...."
                            color: "#5F6368"
                            font.pixelSize: 13
                            visible: !searchField.text && !searchField.activeFocus
                            elide: Text.ElideRight
                        }
                    }

                    // Clear button when typing
                    Rectangle {
                        visible: searchField.text.length > 0
                        Layout.preferredWidth: 24
                        Layout.preferredHeight: 24
                        radius: 12
                        color: clearMouse.containsMouse ? "#E1E6EC" : "transparent"
                        Text {
                            anchors.centerIn: parent
                            text: "✕"
                            font.pixelSize: 12
                            color: "#444746"
                        }
                        MouseArea {
                            id: clearMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: searchField.text = ""
                        }
                    }

                    // Subtle Sparkle icon (like ChromeOS launcher)
                    Text {
                        visible: searchField.text.length === 0
                        text: "✦"
                        font.pixelSize: 15
                        color: "#4285F4"
                    }
                }
            }

            // "Reprendre où vous avez arrêté" Recent Files Section
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 8
                visible: fullRoot.searchText.length === 0 && recentDocsModel.count > 0

                RowLayout {
                    Layout.fillWidth: true
                    Text {
                        Layout.fillWidth: true
                        text: "Reprendre où vous avez arrêté"
                        font.pixelSize: 12
                        font.weight: Font.Medium
                        color: "#444746"
                    }
                    Rectangle {
                        Layout.preferredWidth: 24
                        Layout.preferredHeight: 24
                        radius: 12
                        color: recentToggleMouse.containsMouse ? "#DDE3EA" : "transparent"
                        Text {
                            anchors.centerIn: parent
                            text: fullRoot.recentExpanded ? "⌃" : "⌄"
                            font.pixelSize: 14
                            color: "#444746"
                        }
                        MouseArea {
                            id: recentToggleMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: fullRoot.recentExpanded = !fullRoot.recentExpanded
                        }
                    }
                }

                GridLayout {
                    Layout.fillWidth: true
                    columns: 2
                    columnSpacing: 12
                    rowSpacing: 6
                    visible: fullRoot.recentExpanded

                    Repeater {
                        model: Math.min(4, recentDocsModel.count)
                        delegate: Rectangle {
                            required property int index
                            Layout.fillWidth: true
                            Layout.preferredHeight: 46
                            radius: 12
                            color: docMouse.containsMouse ? "#E1E6EC" : "transparent"

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 8
                                anchors.rightMargin: 8
                                spacing: 10

                                Rectangle {
                                    Layout.preferredWidth: 28
                                    Layout.preferredHeight: 28
                                    radius: 6
                                    color: "#FCE8E6"
                                    Kirigami.Icon {
                                        anchors.centerIn: parent
                                        width: 18
                                        height: 18
                                        source: recentDocsModel.data(recentDocsModel.index(index, 0), Qt.DecorationRole) || "text-x-generic"
                                    }
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 1
                                    Text {
                                        Layout.fillWidth: true
                                        text: recentDocsModel.data(recentDocsModel.index(index, 0), Qt.DisplayRole) || ""
                                        font.pixelSize: 12
                                        font.weight: Font.Medium
                                        color: "#1F1F1F"
                                        elide: Text.ElideRight
                                    }
                                    Text {
                                        Layout.fillWidth: true
                                        text: "Ouvert récemment"
                                        font.pixelSize: 11
                                        color: "#5F6368"
                                        elide: Text.ElideRight
                                    }
                                }
                            }

                            MouseArea {
                                id: docMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    recentDocsModel.trigger(index, "", null)
                                    root.expanded = false
                                }
                            }
                        }
                    }
                }
            }

            // Search Results List (when searching)
            ListView {
                id: searchList
                Layout.fillWidth: true
                Layout.fillHeight: true
                visible: fullRoot.searchText.length > 0
                clip: true
                spacing: 4
                model: runnerModel.count > 0 ? runnerModel.modelForRow(0) : null

                delegate: Rectangle {
                    required property int index
                    required property string display
                    required property var decoration
                    width: searchList.width
                    height: 46
                    radius: 12
                    color: resMouse.containsMouse ? "#E1E6EC" : "transparent"

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 12
                        spacing: 12
                        Kirigami.Icon {
                            Layout.preferredWidth: 28
                            Layout.preferredHeight: 28
                            source: decoration || "application-x-executable"
                        }
                        Text {
                            Layout.fillWidth: true
                            text: display || ""
                            font.pixelSize: 13
                            color: "#1F1F1F"
                            elide: Text.ElideRight
                        }
                    }

                    MouseArea {
                        id: resMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (searchList.model && searchList.model.trigger) {
                                searchList.model.trigger(index, "", null)
                            }
                            root.expanded = false
                        }
                    }
                }
            }

            // 5-Column ChromeOS App Grid (when not searching)
            GridView {
                id: appGrid
                Layout.fillWidth: true
                Layout.fillHeight: true
                visible: fullRoot.searchText.length === 0
                clip: true
                cellWidth: Math.floor(width / 5)
                cellHeight: 92
                model: root.appsModel

                QQC2.ScrollBar.vertical: QQC2.ScrollBar {
                    policy: QQC2.ScrollBar.AsNeeded
                }

                delegate: Item {
                    required property int index
                    required property string display
                    required property var decoration
                    width: appGrid.cellWidth
                    height: appGrid.cellHeight

                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: 4
                        radius: 14
                        color: appMouse.containsMouse ? "#E1E6EC" : "transparent"

                        ColumnLayout {
                            anchors.centerIn: parent
                            width: parent.width - 10
                            spacing: 6

                            Kirigami.Icon {
                                Layout.alignment: Qt.AlignHCenter
                                Layout.preferredWidth: 44
                                Layout.preferredHeight: 44
                                source: decoration || "application-x-executable"
                            }

                            Text {
                                Layout.fillWidth: true
                                horizontalAlignment: Text.AlignHCenter
                                text: display || ""
                                font.pixelSize: 11
                                color: "#1F1F1F"
                                elide: Text.ElideRight
                                maximumLineCount: 1
                            }
                        }

                        MouseArea {
                            id: appMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (root.appsModel) {
                                    root.appsModel.trigger(index, "", null)
                                }
                                root.expanded = false
                            }
                        }
                    }
                }
            }
        }
    }
}
