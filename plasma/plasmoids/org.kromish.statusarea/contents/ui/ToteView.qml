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
    property var iconCache: ({})

    Kromish.ThumbnailRegistrar { id: thumbRegistrar }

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
        var tail = parts[parts.length - 1] || clean
        try {
            return decodeURIComponent(tail)
        } catch (e) {
            return tail
        }
    }

    function iconForUrl(urlStr) {
        var target = String(urlStr || "")
        if (iconCache[target]) return iconCache[target]
        var ext = target.split("?")[0].split("#")[0].split(".").pop().toLowerCase()
        var map = {
            "pdf": "application-pdf",
            "png": "image-x-generic", "jpg": "image-x-generic", "jpeg": "image-x-generic",
            "webp": "image-x-generic", "gif": "image-x-generic", "svg": "image-x-generic",
            "mp4": "video-x-generic", "mkv": "video-x-generic", "webm": "video-x-generic", "avi": "video-x-generic",
            "mp3": "audio-x-generic", "ogg": "audio-x-generic", "flac": "audio-x-generic", "wav": "audio-x-generic",
            "zip": "package-x-generic", "tar": "package-x-generic", "gz": "package-x-generic", "7z": "package-x-generic", "xz": "package-x-generic",
            "odt": "application-vnd.oasis.opendocument.text", "doc": "application-vnd.oasis.opendocument.text", "docx": "application-vnd.oasis.opendocument.text",
            "ods": "application-vnd.oasis.opendocument.spreadsheet", "xls": "application-vnd.oasis.opendocument.spreadsheet", "xlsx": "application-vnd.oasis.opendocument.spreadsheet",
            "odp": "application-vnd.oasis.opendocument.presentation", "ppt": "application-vnd.oasis.opendocument.presentation", "pptx": "application-vnd.oasis.opendocument.presentation",
            "txt": "text-plain", "md": "text-plain", "log": "text-plain", "csv": "text-plain", "json": "text-plain", "xml": "text-plain"
        }
        return map[ext] || "text-x-generic"
    }

    component ToteCard: Rectangle {
        id: card
        property string fileUrl: ""
        property string fileName: ""
        property var fallbackIcon: "text-x-generic"
        property bool pinned: false
        property bool accented: false
        signal openRequested()
        signal togglePinRequested()

        height: 108
        radius: 14
        color: cardMouse.containsMouse ? Kromish.Theme.controlHover : Kromish.Theme.card
        border.width: accented ? 1 : 0
        border.color: accented ? Kromish.Theme.accent : "transparent"

        MouseArea {
            id: cardMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: card.openRequested()
        }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 6
            spacing: 4

            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 68
                radius: 10
                clip: true
                color: Kromish.Theme.control

                Image {
                    id: thumbImg
                    anchors.fill: parent
                    asynchronous: true
                    fillMode: Image.PreserveAspectCrop
                    sourceSize.width: 240
                    sourceSize.height: 160
                    source: !thumbRegistrar.ready || !thumbRegistrar.canThumbnail(card.fileUrl) ? "" : (card.fileUrl ? ("image://kromishthumb/" + encodeURIComponent(card.fileUrl)) : "")
                }

                Kirigami.Icon {
                    anchors.centerIn: parent
                    width: 28
                    height: 28
                    visible: thumbImg.status !== Image.Ready
                    source: card.fallbackIcon
                }

                Rectangle {
                    anchors.top: parent.top
                    anchors.right: parent.right
                    anchors.margins: 4
                    width: 24
                    height: 24
                    radius: 12
                    visible: card.fileUrl !== ""
                    color: pinBtnMouse.containsMouse ? Kromish.Theme.controlHover : Kromish.Theme.card
                    opacity: 0.92

                    Text {
                        anchors.centerIn: parent
                        text: card.pinned ? "★" : "☆"
                        font.pixelSize: 12
                        color: card.pinned ? Kromish.Theme.primary : Kromish.Theme.textMuted
                    }

                    MouseArea {
                        id: pinBtnMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: card.togglePinRequested()
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                Layout.leftMargin: 2
                Layout.rightMargin: 2
                spacing: 5

                Kirigami.Icon {
                    Layout.preferredWidth: 14
                    Layout.preferredHeight: 14
                    source: card.fallbackIcon
                }

                Text {
                    Layout.fillWidth: true
                    textFormat: Text.PlainText
                    text: card.fileName
                    font.pixelSize: 11
                    font.weight: Font.Medium
                    color: Kromish.Theme.text
                    elide: Text.ElideRight
                }
            }
        }
    }

    Flickable {
        id: toteFlick
        anchors.fill: parent
        clip: true
        contentWidth: width
        contentHeight: toteCol.implicitHeight
        boundsBehavior: Flickable.StopAtBounds

        ColumnLayout {
            id: toteCol
            width: toteFlick.width
            spacing: 10

            Text {
                text: i18n("Pinned files")
                font.pixelSize: 15
                font.weight: Font.Medium
                color: Kromish.Theme.text
            }

            // Empty hint when no pinned files yet
            Text {
                visible: toteRoot.getPinnedFiles().length === 0
                Layout.fillWidth: true
                text: i18n("You can pin important files from the suggested files list below (click ☆).")
                font.pixelSize: 12
                color: Kromish.Theme.textSecondary
                wrapMode: Text.WordWrap
            }

            // Pinned Files 2-column Flow
            Flow {
                id: pinFlow
                Layout.fillWidth: true
                spacing: 8
                visible: toteRoot.getPinnedFiles().length > 0

                Repeater {
                    model: toteRoot.getPinnedFiles()
                    delegate: ToteCard {
                        required property string modelData
                        width: Math.floor((pinFlow.width - 8) / 2)
                        fileUrl: modelData
                        fileName: toteRoot.fileBaseName(modelData)
                        fallbackIcon: toteRoot.iconForUrl(modelData)
                        pinned: true
                        accented: true
                        onOpenRequested: {
                            Qt.openUrlExternally(modelData)
                            toteRoot.closeRequested()
                        }
                        onTogglePinRequested: toteRoot.togglePin(modelData)
                    }
                }
            }

            // Suggested Recent Files Header
            RowLayout {
                Layout.fillWidth: true
                visible: recentDocsModel.count > 0
                Text {
                    Layout.fillWidth: true
                    text: i18n("Suggested files")
                    font.pixelSize: 13
                    font.weight: Font.Medium
                    color: Kromish.Theme.textSecondary
                }
                Rectangle {
                    Layout.preferredWidth: Kromish.Theme.hit(24); Layout.preferredHeight: Kromish.Theme.hit(24); radius: width / 2
                    color: sugToggleMouse.containsMouse ? Kromish.Theme.controlHover : "transparent"
                    ChromeIcons { anchors.centerIn: parent; name: toteRoot.suggestedExpanded ? "up" : "down"; size: 14; color: Kromish.Theme.textSecondary }
                    MouseArea {
                        id: sugToggleMouse
                        anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: toteRoot.suggestedExpanded = !toteRoot.suggestedExpanded
                    }
                }
            }

            // Suggested Recent Files 2-column Flow
            Flow {
                id: sugFlow
                Layout.fillWidth: true
                spacing: 8
                visible: toteRoot.suggestedExpanded && recentDocsModel.count > 0

                Repeater {
                    model: recentDocsModel
                    delegate: ToteCard {
                        required property int index
                        required property var model
                        visible: index < 6
                        readonly property string docUrl: String(model.url || "")

                        Component.onCompleted: {
                            if (docUrl && model.decoration) {
                                toteRoot.iconCache[docUrl] = model.decoration
                            }
                        }

                        width: Math.floor((sugFlow.width - 8) / 2)
                        fileUrl: docUrl
                        fileName: String(model.display || "")
                        fallbackIcon: model.decoration || "text-x-generic"
                        pinned: toteRoot.isPinned(docUrl)
                        onOpenRequested: {
                            recentDocsModel.trigger(index, "", null)
                            toteRoot.closeRequested()
                        }
                        onTogglePinRequested: toteRoot.togglePin(docUrl)
                    }
                }
            }
        }
    }
}
