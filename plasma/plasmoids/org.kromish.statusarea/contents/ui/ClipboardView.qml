pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts

import org.kde.plasma.private.clipboard as Clipboard

Item {
    id: clipRoot

    signal closeRequested()

    Clipboard.HistoryModel {
        id: historyModel
    }

    // Copies the entry back to the clipboard by moving it to the top of the history
    function choose(uuid) {
        if (uuid) historyModel.moveToTop(uuid)
        closeRequested()
    }

    function selectFirst() {
        clipList.currentIndex = 0
        clipList.positionViewAtBeginning()
    }

    function showFavorites(starredOnly) {
        historyModel.starredOnly = starredOnly
        Qt.callLater(selectFirst)
    }

    // Ready for the keyboard as soon as the view opens. The view itself takes the keys, not the list:
    // an empty list is hidden and would lose the focus.
    onVisibleChanged: {
        if (!visible) return
        forceActiveFocus()
        Qt.callLater(selectFirst)
    }

    Keys.onUpPressed: clipList.decrementCurrentIndex()
    Keys.onDownPressed: clipList.incrementCurrentIndex()
    Keys.onLeftPressed: showFavorites(false)
    Keys.onRightPressed: showFavorites(true)
    Keys.onReturnPressed: if (clipList.currentItem) choose(clipList.currentItem.model.uuid)
    Keys.onEnterPressed: if (clipList.currentItem) choose(clipList.currentItem.model.uuid)
    Keys.onDeletePressed: {
        var uuid = clipList.currentItem ? clipList.currentItem.model.uuid : ""
        if (uuid) historyModel.remove(uuid)
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 10

        // Header
        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            Text {
                Layout.fillWidth: true
                text: "Presse-papiers"
                font.pixelSize: 15
                font.weight: Font.Medium
                color: "#1F1F1F"
            }

            Rectangle {
                Layout.preferredWidth: clearText.implicitWidth + 18
                Layout.preferredHeight: 30
                radius: 15
                visible: historyModel.count > 0
                color: clearMouse.containsMouse ? "#DCE2E9" : "transparent"
                Text {
                    id: clearText
                    anchors.centerIn: parent
                    text: "Tout effacer"
                    font.pixelSize: 12
                    font.weight: Font.Medium
                    color: "#0B57D0"
                }
                MouseArea {
                    id: clearMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: historyModel.clearHistory()
                }
            }
        }

        // ChromeOS Material You Segmented Filter Pills: Tout | Favoris
        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            Rectangle {
                Layout.preferredWidth: allLbl.implicitWidth + 24
                Layout.preferredHeight: 30
                radius: 15
                color: !historyModel.starredOnly ? "#A8C7FA" : "#E6EBF1"
                Text {
                    id: allLbl
                    anchors.centerIn: parent
                    text: "Tout (" + historyModel.sourceCount + ")"
                    font.pixelSize: 12
                    font.weight: Font.Medium
                    color: !historyModel.starredOnly ? "#041E49" : "#444746"
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: clipRoot.showFavorites(false)
                }
            }

            Rectangle {
                Layout.preferredWidth: favLbl.implicitWidth + 24
                Layout.preferredHeight: 30
                radius: 15
                color: historyModel.starredOnly ? "#A8C7FA" : "#E6EBF1"
                Text {
                    id: favLbl
                    anchors.centerIn: parent
                    text: "★ Favoris (" + historyModel.starredCount + ")"
                    font.pixelSize: 12
                    font.weight: Font.Medium
                    color: historyModel.starredOnly ? "#041E49" : "#444746"
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: clipRoot.showFavorites(true)
                }
            }

            Item { Layout.fillWidth: true }
        }

        // Empty State
        Text {
            visible: historyModel.count === 0
            Layout.fillWidth: true
            Layout.fillHeight: true
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            text: historyModel.starredOnly
                  ? "Aucun favori enregistré (cliquez ☆ sur un élément)"
                  : "Aucun élément dans le presse-papiers"
            font.pixelSize: 13
            color: "#5F6368"
            wrapMode: Text.WordWrap
        }

        // Clipboard History List
        ListView {
            id: clipList
            Layout.fillWidth: true
            Layout.fillHeight: true
            visible: historyModel.count > 0
            clip: true
            spacing: 8
            model: historyModel
            highlightMoveDuration: 80

            delegate: Rectangle {
                required property var model
                required property int index

                width: clipList.width
                implicitHeight: Math.min(76, Math.max(46, entryText.implicitHeight + 20))
                radius: 16
                readonly property bool keyboardCurrent: ListView.isCurrentItem && clipRoot.activeFocus
                color: keyboardCurrent ? "#E8F0FE" : (itemMouse.containsMouse ? "#E6EBF1" : "#F8FAFD")
                border.width: index === 0 && !historyModel.starredOnly ? 1 : 0
                border.color: "#A8C7FA"

                MouseArea {
                    id: itemMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: clipRoot.choose(model.uuid)
                }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 14
                    anchors.rightMargin: 10
                    spacing: 4

                    Text {
                        id: entryText
                        Layout.fillWidth: true
                        text: {
                            var d = (model.display || "").trim()
                            return d.length > 0 ? d : "[Image / Contenu binaire]"
                        }
                        font.pixelSize: 13
                        color: (model.display || "").trim().length > 0 ? "#1F1F1F" : "#5F6368"
                        font.italic: (model.display || "").trim().length === 0
                        wrapMode: Text.WordWrap
                        maximumLineCount: 2
                        elide: Text.ElideRight
                    }

                    // Bookmark / Star button
                    Rectangle {
                        Layout.preferredWidth: 28
                        Layout.preferredHeight: 28
                        radius: 14
                        color: starMouse.containsMouse ? "#DCE2E9" : "transparent"
                        Text {
                            anchors.centerIn: parent
                            text: model.starred ? "★" : "☆"
                            font.pixelSize: 14
                            color: model.starred ? "#0B57D0" : "#5F6368"
                        }
                        MouseArea {
                            id: starMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: model.starred = !model.starred
                        }
                    }

                    // Delete button
                    Rectangle {
                        Layout.preferredWidth: 26
                        Layout.preferredHeight: 26
                        radius: 13
                        color: delMouse.containsMouse ? "#DCE2E9" : "transparent"
                        Text {
                            anchors.centerIn: parent
                            text: "✕"
                            font.pixelSize: 11
                            color: "#444746"
                        }
                        MouseArea {
                            id: delMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (model.uuid) {
                                    historyModel.remove(model.uuid)
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
