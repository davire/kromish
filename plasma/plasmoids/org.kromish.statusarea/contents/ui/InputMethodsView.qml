pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts

import org.kde.plasma.plasmoid

import org.kromish.tray as Kromish

Item {
    id: inputRoot

    required property var trayModel
    property bool shown: false
    signal closeRequested()
    signal runCommand(string cmd)

    property string searchQuery: ""
    property string copiedChar: ""

    readonly property var defaultEmojis: ["😀", "😂", "❤️", "👍", "🎉", "🔥", "✨", "🚀", "👀", "🙏", "✅", "⚡"]

    Kromish.InputHelper {
        id: inputHelper
    }

    // Each request, from the shortcut, makes the view ready to type a search
    property int searchRequests: 0
    onSearchRequestsChanged: Qt.callLater(() => charSearchInput.forceActiveFocus())

    onShownChanged: {
        if (shown) {
            inputHelper.ensureLoaded()
        } else {
            charSearchInput.text = ""
        }
    }

    Timer {
        id: copiedTimer
        interval: 1400
        repeat: false
        onTriggered: inputRoot.copiedChar = ""
    }

    function getRecentEmojis() {
        var raw = Plasmoid.configuration.recentEmojis
        var out = []
        if (raw && raw.length !== undefined) {
            for (var i = 0; i < raw.length; i++) {
                if (raw[i]) out.push(String(raw[i]))
            }
        }
        return out
    }

    function pickChar(ch) {
        if (!ch) return
        inputHelper.copyText(ch)
        copiedChar = ch
        copiedTimer.restart()

        var list = getRecentEmojis().filter(function(item) { return item !== ch })
        list.unshift(ch)
        if (list.length > 16) list = list.slice(0, 16)
        Plasmoid.configuration.recentEmojis = list
    }

    readonly property var searchResults: {
        void inputHelper.ready
        return searchQuery.trim() ? inputHelper.searchChars(searchQuery, 36) : []
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 10

        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            Text {
                Layout.fillWidth: true
                text: i18n("Input methods")
                font.pixelSize: 15
                font.weight: Font.Medium
                color: Kromish.Theme.text
            }
            Text {
                visible: inputRoot.copiedChar !== ""
                text: i18n("%1 copied", inputRoot.copiedChar)
                font.pixelSize: 11
                font.weight: Font.Medium
                color: Kromish.Theme.primary
            }
            Rectangle {
                Layout.preferredWidth: 32; Layout.preferredHeight: 32; radius: 16
                color: kbdGearMouse.containsMouse ? Kromish.Theme.controlHover : "transparent"
                ChromeIcons { anchors.centerIn: parent; name: "settings"; size: 18; color: Kromish.Theme.textSecondary }
                MouseArea {
                    id: kbdGearMouse
                    anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        inputRoot.closeRequested()
                        inputRoot.runCommand("systemsettings kcm_keyboard")
                    }
                }
            }
        }

        // Keyboard layouts list
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: Math.min(110, Math.max(54, layoutList.contentHeight + 12))
            radius: 16
            color: Kromish.Theme.card

            ListView {
                id: layoutList
                anchors.fill: parent
                anchors.margins: 6
                clip: true
                spacing: 4
                model: inputRoot.trayModel ? inputRoot.trayModel.keyboardLayouts : []

                delegate: Rectangle {
                    required property var modelData
                    readonly property bool selected: inputRoot.trayModel && inputRoot.trayModel.currentLayoutIndex === modelData.index
                    width: ListView.view.width
                    height: 38
                    radius: 12
                    color: layMouse.containsMouse ? Kromish.Theme.control : "transparent"

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 10
                        anchors.rightMargin: 10
                        spacing: 10

                        Text {
                            Layout.preferredWidth: 32
                            text: modelData.code || ""
                            font.pixelSize: 12
                            font.weight: Font.Bold
                            color: selected ? Kromish.Theme.primary : Kromish.Theme.textSecondary
                        }

                        Text {
                            Layout.fillWidth: true
                            text: modelData.name || ""
                            font.pixelSize: 13
                            font.weight: selected ? Font.Medium : Font.Normal
                            color: Kromish.Theme.text
                            elide: Text.ElideRight
                        }

                        ChromeIcons {
                            visible: selected
                            name: "check"
                            size: 16
                            color: Kromish.Theme.primary
                        }
                    }

                    MouseArea {
                        id: layMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (inputRoot.trayModel) {
                                inputRoot.trayModel.setKeyboardLayout(modelData.index)
                            }
                        }
                    }
                }
            }
        }

        // Integrated Emoji & Unicode Search Bar
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 36
            radius: 18
            color: Kromish.Theme.field
            border.width: 1
            border.color: charSearchInput.activeFocus ? Kromish.Theme.primary : Kromish.Theme.outline

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 12
                anchors.rightMargin: 8
                spacing: 6

                TextInput {
                    id: charSearchInput
                    Layout.fillWidth: true
                    font.pixelSize: 12
                    color: Kromish.Theme.text
                    clip: true
                    verticalAlignment: TextInput.AlignVCenter
                    onTextChanged: inputRoot.searchQuery = text

                    Text {
                        anchors.fill: parent
                        verticalAlignment: Text.AlignVCenter
                        text: i18n("Emoji or Unicode (e.g. heart, 2764)...")
                        font.pixelSize: 12
                        color: Kromish.Theme.textMuted
                        visible: !charSearchInput.text
                        elide: Text.ElideRight
                    }
                }

                Rectangle {
                    visible: charSearchInput.text.length > 0
                    Layout.preferredWidth: Kromish.Theme.hit(22)
                    Layout.preferredHeight: Kromish.Theme.hit(22)
                    radius: width / 2
                    color: clearCharMouse.containsMouse ? Kromish.Theme.controlHover : "transparent"
                    Text { anchors.centerIn: parent; text: "✕"; font.pixelSize: 11; color: Kromish.Theme.textSecondary }
                    MouseArea {
                        id: clearCharMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: charSearchInput.text = ""
                    }
                }
            }
        }

        // Recent Emojis / Search Results Area
        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            radius: 16
            color: Kromish.Theme.card

            Flickable {
                id: charFlick
                anchors.fill: parent
                anchors.margins: 10
                clip: true
                contentWidth: width
                contentHeight: charCol.implicitHeight
                boundsBehavior: Flickable.StopAtBounds

                ColumnLayout {
                    id: charCol
                    width: charFlick.width
                    spacing: 8

                    // Empty search: Recent + Quick Emojis
                    ColumnLayout {
                        Layout.fillWidth: true
                        visible: inputRoot.searchQuery.trim() === ""
                        spacing: 6

                        Text {
                            visible: inputRoot.getRecentEmojis().length > 0
                            text: i18n("Recent")
                            font.pixelSize: 11
                            font.weight: Font.Medium
                            color: Kromish.Theme.textSecondary
                        }

                        Flow {
                            Layout.fillWidth: true
                            visible: inputRoot.getRecentEmojis().length > 0
                            spacing: 4
                            Repeater {
                                model: inputRoot.getRecentEmojis()
                                delegate: Rectangle {
                                    required property string modelData
                                    width: 34; height: 34; radius: 10
                                    color: recMouse.containsMouse ? Kromish.Theme.controlHover : "transparent"
                                    Text { anchors.centerIn: parent; textFormat: Text.PlainText; text: modelData; font.pixelSize: 18 }
                                    MouseArea {
                                        id: recMouse
                                        anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                        onClicked: inputRoot.pickChar(modelData)
                                    }
                                }
                            }
                        }

                        Text {
                            text: i18n("Quick emojis")
                            font.pixelSize: 11
                            font.weight: Font.Medium
                            color: Kromish.Theme.textSecondary
                        }

                        Flow {
                            Layout.fillWidth: true
                            spacing: 4
                            Repeater {
                                model: inputRoot.defaultEmojis
                                delegate: Rectangle {
                                    required property string modelData
                                    width: 34; height: 34; radius: 10
                                    color: defMouse.containsMouse ? Kromish.Theme.controlHover : "transparent"
                                    Text { anchors.centerIn: parent; textFormat: Text.PlainText; text: modelData; font.pixelSize: 18 }
                                    MouseArea {
                                        id: defMouse
                                        anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                        onClicked: inputRoot.pickChar(modelData)
                                    }
                                }
                            }
                        }
                    }

                    // Search Results (Emojis + Unicode characters)
                    ColumnLayout {
                        Layout.fillWidth: true
                        visible: inputRoot.searchQuery.trim() !== ""
                        spacing: 6

                        Text {
                            visible: inputRoot.searchResults.length === 0
                            text: inputHelper.ready ? i18n("No characters found") : i18n("Loading Unicode table...")
                            font.pixelSize: 12
                            color: Kromish.Theme.textMuted
                        }

                        Flow {
                            Layout.fillWidth: true
                            spacing: 4
                            Repeater {
                                model: inputRoot.searchResults
                                delegate: Rectangle {
                                    required property var modelData
                                    width: 36; height: 36; radius: 10
                                    color: resMouse.containsMouse ? Kromish.Theme.controlHover : Kromish.Theme.control
                                    Text {
                                        anchors.centerIn: parent
                                        textFormat: Text.PlainText
                                        text: modelData.ch
                                        font.pixelSize: 18
                                        color: Kromish.Theme.text
                                    }
                                    MouseArea {
                                        id: resMouse
                                        anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                        onClicked: inputRoot.pickChar(modelData.ch)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        // Bottom Bar: Emoji Picker + Keyboard Layout Map (tastenbrett)
        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            Rectangle {
                Layout.preferredWidth: 34; Layout.preferredHeight: 34; radius: 17
                color: emojiMouse.containsMouse ? Kromish.Theme.controlHover : "transparent"
                Text { anchors.centerIn: parent; text: "☺"; font.pixelSize: 17; color: Kromish.Theme.textSecondary }
                MouseArea {
                    id: emojiMouse
                    anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        inputRoot.closeRequested()
                        inputRoot.runCommand("plasma-emojier")
                    }
                }
            }

            Rectangle {
                visible: inputHelper.hasKeymapTool
                Layout.preferredWidth: keymapLbl.implicitWidth + 24
                Layout.preferredHeight: 32
                radius: 16
                color: keymapMouse.containsMouse ? Kromish.Theme.controlHover : Kromish.Theme.control
                Text {
                    id: keymapLbl
                    anchors.centerIn: parent
                    text: i18n("Keyboard layout")
                    font.pixelSize: 12
                    font.weight: Font.Medium
                    color: Kromish.Theme.text
                }
                MouseArea {
                    id: keymapMouse
                    anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        inputRoot.closeRequested()
                        inputRoot.runCommand("tastenbrett")
                    }
                }
            }

            Item { Layout.fillWidth: true }
        }
    }
}
