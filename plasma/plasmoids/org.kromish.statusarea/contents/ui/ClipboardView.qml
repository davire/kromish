pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts

import org.kde.kdeconnect as KDEConnect
import org.kde.kitemmodels as KItemModels
import org.kde.plasma.private.clipboard as Clipboard

import org.kromish.tray as Kromish

Item {
    id: clipRoot

    // Whether the user sees this view; "visible" stays true when the panel closes
    property bool shown: false
    signal closeRequested()

    KDEConnect.DevicesModel {
        id: phoneDevices
        displayFilter: KDEConnect.DevicesModel.Paired | KDEConnect.DevicesModel.Reachable
    }

    Kromish.PhoneHelper {
        id: phoneHelper
    }

    Clipboard.HistoryModel {
        id: historyModel
    }

    // What has been typed since the view opened. Letters go here, arrows keep moving in the list.
    property string search: ""
    onSearchChanged: Qt.callLater(selectFirst)

    // Without case nor accents
    function folded(text) {
        return text.normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLowerCase()
    }

    KItemModels.KSortFilterProxyModel {
        id: foundModel
        sourceModel: historyModel
        filterRowCallback: {
            var wanted = clipRoot.folded(clipRoot.search) // a new function, so a new filtering, for each search
            return function(row, parent) {
                return wanted === "" || clipRoot.folded(String(historyModel.data(historyModel.index(row, 0, parent), Qt.DisplayRole) || "")).indexOf(wanted) !== -1
            }
        }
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
    onShownChanged: {
        if (!shown) return
        search = ""
        forceActiveFocus()
        Qt.callLater(selectFirst)
    }

    Keys.onPressed: function(event) {
        if (event.key === Qt.Key_Backspace) {
            search = search.slice(0, -1)
        } else if (event.key === Qt.Key_Escape && search !== "") {
            search = ""
        } else if (event.key === Qt.Key_S && (event.modifiers & Qt.ControlModifier)) {
            if (clipList.currentItem) clipList.currentItem.model.starred = !clipList.currentItem.model.starred
        } else if (/^[^\u0000-\u001f\u007f]+$/.test(event.text) && !(event.modifiers & (Qt.ControlModifier | Qt.MetaModifier))) {
            search += event.text
        } else {
            return
        }
        event.accepted = true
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

        SwipeWheel { list: clipList } // two fingers sideways on a touchpad

        // Header
        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            Text {
                Layout.fillWidth: true
                text: clipRoot.search === "" ? i18n("Clipboard") : i18n("Search: %1", clipRoot.search)
                textFormat: Text.PlainText
                elide: Text.ElideLeft
                font.pixelSize: 15
                font.weight: Font.Medium
                color: Kromish.Theme.text
            }

            Rectangle {
                Layout.preferredWidth: clearText.implicitWidth + 18
                Layout.preferredHeight: 30
                radius: 15
                visible: historyModel.count > 0
                color: clearMouse.containsMouse ? Kromish.Theme.controlHover : "transparent"
                Text {
                    id: clearText
                    anchors.centerIn: parent
                    text: i18n("Clear all")
                    font.pixelSize: 12
                    font.weight: Font.Medium
                    color: Kromish.Theme.primary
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
                color: !historyModel.starredOnly ? Kromish.Theme.accent : Kromish.Theme.control
                Text {
                    id: allLbl
                    anchors.centerIn: parent
                    text: i18n("All (%1)", historyModel.sourceCount)
                    font.pixelSize: 12
                    font.weight: Font.Medium
                    color: !historyModel.starredOnly ? Kromish.Theme.accentText : Kromish.Theme.textSecondary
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
                color: historyModel.starredOnly ? Kromish.Theme.accent : Kromish.Theme.control
                Text {
                    id: favLbl
                    anchors.centerIn: parent
                    text: i18n("★ Favorites (%1)", historyModel.starredCount)
                    font.pixelSize: 12
                    font.weight: Font.Medium
                    color: historyModel.starredOnly ? Kromish.Theme.accentText : Kromish.Theme.textSecondary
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
            visible: clipList.count === 0
            Layout.fillWidth: true
            Layout.fillHeight: true
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            text: clipRoot.search !== "" ? i18n("No results") : historyModel.starredOnly
                  ? i18n("No favorites saved (click ☆ on an item)")
                  : i18n("No items in clipboard")
            font.pixelSize: 13
            color: Kromish.Theme.textMuted
            wrapMode: Text.WordWrap
        }

        // Clipboard History List
        ListView {
            id: clipList
            Layout.fillWidth: true
            Layout.fillHeight: true
            visible: count > 0
            clip: true
            spacing: 8
            model: foundModel
            highlightMoveDuration: 80

            delegate: Rectangle {
                id: clipEntry
                required property var model
                required property int index

                width: clipList.width
                implicitHeight: Math.min(76, Math.max(46, entryText.implicitHeight + 20))
                radius: 16
                readonly property bool keyboardCurrent: ListView.isCurrentItem && clipRoot.activeFocus
                color: keyboardCurrent ? Kromish.Theme.selection : (itemHover.hovered ? Kromish.Theme.control : Kromish.Theme.card)
                border.width: index === 0 && !historyModel.starredOnly ? 1 : 0
                border.color: Kromish.Theme.accent

                // Swiped sideways, the entry leaves the history, as with its ✕
                readonly property alias swipe: entrySwipe
                transform: entrySwipe.shift
                opacity: entrySwipe.fade
                SwipeHandler {
                    id: entrySwipe
                    onDismissed: if (clipEntry.model.uuid) historyModel.remove(clipEntry.model.uuid)
                }
                // Handlers, not a MouseArea: they share the press with the swipe
                HoverHandler {
                    id: itemHover
                    cursorShape: Qt.PointingHandCursor
                }
                TapHandler {
                    onTapped: clipRoot.choose(clipEntry.model.uuid)
                }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 14
                    anchors.rightMargin: 10
                    spacing: 4

                    Text {
                        id: entryText
                        Layout.fillWidth: true
                        textFormat: Text.PlainText
                        text: {
                            var d = (model.display || "").trim()
                            return d.length > 0 ? d : i18n("[Image / Binary content]")
                        }
                        font.pixelSize: 13
                        color: (model.display || "").trim().length > 0 ? Kromish.Theme.text : Kromish.Theme.textMuted
                        font.italic: (model.display || "").trim().length === 0
                        wrapMode: Text.WordWrap
                        maximumLineCount: 2
                        elide: Text.ElideRight
                    }

                    // Send to phone button (when a paired, reachable phone is connected)
                    Rectangle {
                        id: phoneSendBtn
                        property bool sent: false
                        visible: phoneDevices.count > 0 && (model.display || "").trim().length > 0
                        Layout.preferredWidth: Kromish.Theme.hit(26)
                        Layout.preferredHeight: Kromish.Theme.hit(26)
                        radius: width / 2
                        color: phoneSendMouse.containsMouse ? Kromish.Theme.controlHover : "transparent"
                        ChromeIcons {
                            anchors.centerIn: parent
                            name: phoneSendBtn.sent ? "check" : "phone"
                            size: 14
                            color: phoneSendBtn.sent ? Kromish.Theme.primary : Kromish.Theme.textMuted
                        }
                        Timer {
                            id: sentResetTimer
                            interval: 1500
                            repeat: false
                            onTriggered: phoneSendBtn.sent = false
                        }
                        MouseArea {
                            id: phoneSendMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                phoneHelper.sendTextToDefaultPhone(String(model.display || ""))
                                phoneSendBtn.sent = true
                                sentResetTimer.restart()
                            }
                        }
                    }

                    // Bookmark / Star button
                    Rectangle {
                        Layout.preferredWidth: Kromish.Theme.hit(28)
                        Layout.preferredHeight: Kromish.Theme.hit(28)
                        radius: width / 2
                        color: starMouse.containsMouse ? Kromish.Theme.controlHover : "transparent"
                        Text {
                            anchors.centerIn: parent
                            text: model.starred ? "★" : "☆"
                            font.pixelSize: 14
                            color: model.starred ? Kromish.Theme.primary : Kromish.Theme.textMuted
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
                        Layout.preferredWidth: Kromish.Theme.hit(26)
                        Layout.preferredHeight: Kromish.Theme.hit(26)
                        radius: width / 2
                        color: delMouse.containsMouse ? Kromish.Theme.controlHover : "transparent"
                        Text {
                            anchors.centerIn: parent
                            text: "✕"
                            font.pixelSize: 11
                            color: Kromish.Theme.textSecondary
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
