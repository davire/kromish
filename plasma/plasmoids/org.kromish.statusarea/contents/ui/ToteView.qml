pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts

import org.kde.kirigami as Kirigami
import org.kde.plasma.plasmoid
import org.kde.plasma.private.kicker as Kicker

import org.kromish.tray as Kromish

Item {
    id: toteRoot

    signal closeRequested()

    property bool suggestedExpanded: true

    Kicker.RecentUsageModel {
        id: recentDocsModel
        shownItems: Kicker.RecentUsageModel.OnlyDocs
    }

    function getPinnedFiles() {
        var raw = Plasmoid.configuration.pinnedFiles
        var out = []
        if (raw && raw.length !== undefined) {
            for (var i = 0; i < raw.length; i++) {
                if (raw[i]) out.push(String(raw[i]))
            }
        }
        return out
    }

    function isPinned(urlStr) {
        return getPinnedFiles().indexOf(urlStr) !== -1
    }

    function togglePin(urlStr) {
        if (!urlStr) return
        var list = getPinnedFiles()
        var idx = list.indexOf(urlStr)
        if (idx === -1) list.push(urlStr)
        else list.splice(idx, 1)
        Plasmoid.configuration.pinnedFiles = list
    }

    function fileBaseName(urlStr) {
        var clean = String(urlStr).replace(/^file:\/\//, "")
        var parts = clean.split("/")
        return decodeURIComponent(parts[parts.length - 1] || clean)
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 10

        Text {
            text: "Fichiers épinglés"
            font.pixelSize: 15
            font.weight: Font.Medium
            color: Kromish.Theme.text
        }

        // Empty hint when no pinned files yet
        Text {
            visible: toteRoot.getPinnedFiles().length === 0
            Layout.fillWidth: true
            text: "Vous pouvez épingler des fichiers importants depuis la liste des fichiers suggérés ci-dessous (cliquez ☆)."
            font.pixelSize: 12
            color: Kromish.Theme.textSecondary
            wrapMode: Text.WordWrap
        }

        // Pinned Files Grid
        GridLayout {
            Layout.fillWidth: true
            columns: 2
            columnSpacing: 8
            rowSpacing: 8
            visible: toteRoot.getPinnedFiles().length > 0

            Repeater {
                model: toteRoot.getPinnedFiles()
                delegate: Rectangle {
                    required property string modelData
                    Layout.fillWidth: true
                    Layout.preferredHeight: 42
                    radius: 12
                    color: pinFileMouse.containsMouse ? Kromish.Theme.controlHover : Kromish.Theme.card
                    border.width: 1
                    border.color: Kromish.Theme.accent

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 10
                        anchors.rightMargin: 6
                        spacing: 6
                        Kirigami.Icon { Layout.preferredWidth: 18; Layout.preferredHeight: 18; source: "text-x-generic" }
                        Text {
                            Layout.fillWidth: true
                            textFormat: Text.PlainText
                            text: toteRoot.fileBaseName(modelData)
                            font.pixelSize: 12
                            color: Kromish.Theme.text
                            elide: Text.ElideRight
                        }
                        Rectangle {
                            Layout.preferredWidth: 22; Layout.preferredHeight: 22; radius: 11
                            color: unpinMouse.containsMouse ? Kromish.Theme.inactive : "transparent"
                            Text { anchors.centerIn: parent; text: "★"; font.pixelSize: 11; color: Kromish.Theme.primary }
                            MouseArea {
                                id: unpinMouse
                                anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: toteRoot.togglePin(modelData)
                            }
                        }
                    }

                    MouseArea {
                        id: pinFileMouse
                        anchors.fill: parent
                        anchors.rightMargin: 28
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            Qt.openUrlExternally(modelData)
                            toteRoot.closeRequested()
                        }
                    }
                }
            }
        }

        // Suggested Recent Files Header
        RowLayout {
            Layout.fillWidth: true
            visible: recentDocsModel.count > 0
            Text {
                Layout.fillWidth: true
                text: "Fichiers suggérés"
                font.pixelSize: 13
                font.weight: Font.Medium
                color: Kromish.Theme.textSecondary
            }
            Rectangle {
                Layout.preferredWidth: 24; Layout.preferredHeight: 24; radius: 12
                color: sugToggleMouse.containsMouse ? Kromish.Theme.controlHover : "transparent"
                ChromeIcons { anchors.centerIn: parent; name: toteRoot.suggestedExpanded ? "up" : "down"; size: 14; color: Kromish.Theme.textSecondary }
                MouseArea {
                    id: sugToggleMouse
                    anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    onClicked: toteRoot.suggestedExpanded = !toteRoot.suggestedExpanded
                }
            }
        }

        // Suggested Recent Files 2-column Grid
        GridLayout {
            Layout.fillWidth: true
            columns: 2
            columnSpacing: 8
            rowSpacing: 8
            visible: toteRoot.suggestedExpanded && recentDocsModel.count > 0

            Repeater {
                model: Math.min(6, recentDocsModel.count)
                delegate: Rectangle {
                    required property int index
                    readonly property string docUrl: String(recentDocsModel.data(recentDocsModel.index(index, 0), Qt.UserRole + 1) || "")
                    readonly property string docName: String(recentDocsModel.data(recentDocsModel.index(index, 0), Qt.DisplayRole) || "")

                    Layout.fillWidth: true
                    Layout.preferredHeight: 42
                    radius: 12
                    color: sugMouse.containsMouse ? Kromish.Theme.controlHover : Kromish.Theme.card

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 10
                        anchors.rightMargin: 6
                        spacing: 6
                        Kirigami.Icon {
                            Layout.preferredWidth: 18
                            Layout.preferredHeight: 18
                            source: recentDocsModel.data(recentDocsModel.index(index, 0), Qt.DecorationRole) || "text-x-generic"
                        }
                        Text {
                            Layout.fillWidth: true
                            textFormat: Text.PlainText
                            text: docName
                            font.pixelSize: 12
                            color: Kromish.Theme.text
                            elide: Text.ElideRight
                        }
                        Rectangle {
                            Layout.preferredWidth: 22; Layout.preferredHeight: 22; radius: 11
                            color: sugPinMouse.containsMouse ? Kromish.Theme.controlHover : "transparent"
                            visible: docUrl !== ""
                            Text {
                                anchors.centerIn: parent
                                text: toteRoot.isPinned(docUrl) ? "★" : "☆"
                                font.pixelSize: 11
                                color: toteRoot.isPinned(docUrl) ? Kromish.Theme.primary : Kromish.Theme.textMuted
                            }
                            MouseArea {
                                id: sugPinMouse
                                anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: toteRoot.togglePin(docUrl)
                            }
                        }
                    }

                    MouseArea {
                        id: sugMouse
                        anchors.fill: parent
                        anchors.rightMargin: 26
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            recentDocsModel.trigger(index, "", null)
                            toteRoot.closeRequested()
                        }
                    }
                }
            }
        }

        Item { Layout.fillHeight: true }
    }
}
