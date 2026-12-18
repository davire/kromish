pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import QtQuick.Window

import org.kde.kirigami as Kirigami
import org.kde.milou as Milou
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.plasmoid
import org.kde.plasma.private.kicker as Kicker
import org.kromish.tray as KromishTray

PlasmoidItem {
    id: root

    preferredRepresentation: compactRepresentation
    readonly property bool isDark: Kirigami.Theme.backgroundColor.hslLightness < 0.5
    Binding { target: KromishTray.Theme; property: "isDark"; value: root.isDark }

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

    KromishTray.TrayModel {
        id: trayHelper
    }

    KromishTray.ShelfPins {
        id: shelfPins
    }

    // Circular Kromish Launcher Button on the Shelf
    compactRepresentation: Item {
        id: compactRoot
        implicitWidth: 40
        implicitHeight: 40
        Layout.minimumWidth: 40
        Layout.minimumHeight: 40

        KromishTray.PanelClickWatcher {
            target: compactRoot
            active: root.expanded
            onClickedOutside: root.expanded = false
        }

        Rectangle {
            anchors.centerIn: parent
            width: 34
            height: 34
            radius: 17
            color: root.expanded ? (root.isDark ? Qt.darker(trayHelper.accentPrimaryColor, 1.35) : trayHelper.accentColor) : (compactMouse.containsMouse ? (root.isDark ? "#333538" : "#DCE2E9") : "transparent")

            Behavior on color {
                ColorAnimation { duration: 140 }
            }

            // Outer ring
            Rectangle {
                anchors.centerIn: parent
                width: 20
                height: 20
                radius: 10
                color: "transparent"
                border.width: 1.6
                border.color: root.expanded ? (root.isDark ? "#D3E3FD" : "#041E49") : (root.isDark ? "#C4C7C5" : "#444746")
            }

            // Inner filled disc
            Rectangle {
                anchors.centerIn: parent
                width: 10
                height: 10
                radius: 5
                color: root.expanded ? (root.isDark ? "#D3E3FD" : "#041E49") : (root.isDark ? "#E3E3E3" : "#1F1F1F")
            }
        }

        MouseArea {
            id: compactMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            // Swiped up from the shelf, by a finger or the held pointer, the launcher opens
            property real pressY: 0
            property bool swiped: false
            onPressed: mouse => { pressY = mouse.y; swiped = false }
            onPositionChanged: mouse => {
                if (!pressed || swiped || pressY - mouse.y < 24) return
                swiped = true
                root.expanded = true
            }
            onClicked: if (!swiped) root.expanded = !root.expanded
        }
    }

    // Kromish Launcher Card Popup
    fullRepresentation: Item {
        id: fullRoot
        // 108 pixels a column of applications: 540 with the 5 of ChromeOS
        readonly property int columns: Plasmoid.configuration.gridColumns || 5
        implicitWidth: columns * 108
        implicitHeight: 620
        Layout.minimumWidth: columns * 100
        Layout.minimumHeight: 540
        Layout.preferredWidth: columns * 108
        Layout.preferredHeight: 620

        property string searchText: ""
        property bool recentExpanded: true
        readonly property bool shown: root.expanded && visible

        onShownChanged: {
            if (shown) {
                searchField.text = ""
                Qt.callLater(function() { searchField.forceActiveFocus() })
            }
        }

        Connections {
            target: fullRoot.Window.window
            function onActiveChanged() {
                if (fullRoot.shown && fullRoot.Window.active) {
                    searchField.forceActiveFocus()
                }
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
                color: root.isDark ? "#1E1F22" : "#FFFFFF"
                border.width: 1
                border.color: searchField.activeFocus ? "#A8C7FA" : (root.isDark ? "#3C4043" : "#DDE3EA")

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 14
                    anchors.rightMargin: 14
                    spacing: 10

                    // Clean KRunner Search Icon
                    Kirigami.Icon {
                        Layout.preferredWidth: 18
                        Layout.preferredHeight: 18
                        source: "search"
                    }

                    TextInput {
                        id: searchField
                        focus: true
                        Layout.fillWidth: true
                        font.pixelSize: 14
                        color: root.isDark ? "#E3E3E3" : "#1F1F1F"
                        clip: true
                        verticalAlignment: TextInput.AlignVCenter
                        Keys.forwardTo: [krunnerResults]
                        onTextChanged: fullRoot.searchText = text.trim()

                        Text {
                            anchors.fill: parent
                            verticalAlignment: Text.AlignVCenter
                            text: i18n("Search apps, files, calculations (KRunner)...")
                            color: root.isDark ? "#9AA0A6" : "#5F6368"
                            font.pixelSize: 13
                            visible: !searchField.text
                            elide: Text.ElideRight
                        }
                    }

                    // Clear button when typing
                    Rectangle {
                        visible: searchField.text.length > 0
                        Layout.preferredWidth: KromishTray.Theme.hit(24)
                        Layout.preferredHeight: KromishTray.Theme.hit(24)
                        radius: width / 2
                        color: clearMouse.containsMouse ? KromishTray.Theme.controlHover : "transparent"
                        Text {
                            anchors.centerIn: parent
                            text: "✕"
                            font.pixelSize: 12
                            color: KromishTray.Theme.textSecondary
                        }
                        MouseArea {
                            id: clearMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: searchField.text = ""
                        }
                    }
                }
            }

            // "Continue where you left off": recent files
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 8
                visible: Plasmoid.configuration.showRecentFiles && fullRoot.searchText.length === 0 && recentDocsModel.count > 0

                RowLayout {
                    Layout.fillWidth: true
                    Text {
                        Layout.fillWidth: true
                        text: i18n("Pick up where you left off")
                        font.pixelSize: 12
                        font.weight: Font.Medium
                        color: root.isDark ? "#9AA0A6" : "#444746"
                    }
                    Rectangle {
                        Layout.preferredWidth: KromishTray.Theme.hit(24)
                        Layout.preferredHeight: KromishTray.Theme.hit(24)
                        radius: width / 2
                        color: recentToggleMouse.containsMouse ? (root.isDark ? "#333538" : "#DDE3EA") : "transparent"
                        Text {
                            anchors.centerIn: parent
                            text: fullRoot.recentExpanded ? "⌃" : "⌄"
                            font.pixelSize: 14
                            color: root.isDark ? "#9AA0A6" : "#444746"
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
                        model: recentDocsModel
                        delegate: Rectangle {
                            required property int index
                            required property var model
                            visible: index < Plasmoid.configuration.recentFilesCount
                            readonly property string docUrl: String(model.url || "")
                            Layout.fillWidth: true
                            Layout.preferredHeight: visible ? 46 : 0
                            radius: 12
                            color: docMouse.containsMouse ? (root.isDark ? "#333538" : "#E1E6EC") : "transparent"

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 8
                                anchors.rightMargin: 8
                                spacing: 10

                                Rectangle {
                                    Layout.preferredWidth: 28
                                    Layout.preferredHeight: 28
                                    radius: 6
                                    color: root.isDark ? "#3C2B2B" : "#FCE8E6"
                                    Kirigami.Icon {
                                        anchors.centerIn: parent
                                        width: 18
                                        height: 18
                                        source: model.decoration || "text-x-generic"
                                    }
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 1
                                    Text {
                                        Layout.fillWidth: true
                                        textFormat: Text.PlainText
                                        text: model.display || ""
                                        font.pixelSize: 12
                                        font.weight: Font.Medium
                                        color: root.isDark ? "#E3E3E3" : "#1F1F1F"
                                        elide: Text.ElideRight
                                    }
                                    Text {
                                        Layout.fillWidth: true
                                        text: index < 4 ? trayHelper.formatFileOpenedTime(docUrl) : ""
                                        font.pixelSize: 11
                                        color: root.isDark ? "#9AA0A6" : "#5F6368"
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

            // KRunner Search Results (when searching) — ChromeOS Material You rounded card
            Rectangle {
                Layout.fillWidth: true
                Layout.fillHeight: true
                visible: fullRoot.searchText.length > 0
                radius: 16
                color: root.isDark ? "#282A2E" : "#F8FAFD"
                border.width: 1
                border.color: root.isDark ? "#3C4043" : "#E1E3E6"
                clip: true

                Milou.ResultsView {
                    id: krunnerResults
                    anchors.fill: parent
                    anchors.margins: 8
                    queryString: fullRoot.searchText
                    queryField: searchField
                    clip: true
                    spacing: 2
                    highlight: Item {}
                    onActivated: root.expanded = false

                    QQC2.ScrollBar.vertical: QQC2.ScrollBar {
                        policy: QQC2.ScrollBar.AsNeeded
                    }

                    section.delegate: Item {
                        required property string section
                        width: krunnerResults.width
                        height: section.length > 0 ? 28 : 0
                        visible: section.length > 0

                        Text {
                            anchors.left: parent.left
                            anchors.leftMargin: 10
                            anchors.bottom: parent.bottom
                            anchors.bottomMargin: 4
                            textFormat: Text.PlainText
                            text: section
                            font.pixelSize: 11
                            font.weight: Font.Medium
                            color: root.isDark ? "#9AA0A6" : "#5F6368"
                        }
                    }

                    delegate: Item {
                        required property int index
                        required property var model
                        readonly property bool isCurrent: ListView.isCurrentItem
                        width: krunnerResults.width
                        height: 50

                        Rectangle {
                            anchors.fill: parent
                            anchors.leftMargin: 2
                            anchors.rightMargin: 2
                            radius: 12
                            color: (resultMouse.containsMouse || isCurrent)
                                ? (root.isDark ? "#394457" : "#E8F0FE")
                                : "transparent"

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 10
                                anchors.rightMargin: 12
                                spacing: 12

                                Rectangle {
                                    Layout.preferredWidth: 34
                                    Layout.preferredHeight: 34
                                    radius: 10
                                    color: root.isDark ? "#1E1F22" : "#FFFFFF"
                                    border.width: 1
                                    border.color: root.isDark ? "#3C4043" : "#E8EAED"

                                    Kirigami.Icon {
                                        anchors.centerIn: parent
                                        width: 22
                                        height: 22
                                        source: model.decoration || "application-x-executable"
                                    }
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 1

                                    Text {
                                        Layout.fillWidth: true
                                        textFormat: Text.PlainText
                                        text: model.display || ""
                                        font.pixelSize: 13
                                        font.weight: Font.Medium
                                        color: root.isDark ? "#E3E3E3" : "#1F1F1F"
                                        elide: Text.ElideRight
                                    }

                                    Text {
                                        Layout.fillWidth: true
                                        visible: (model.subtext || "").length > 0
                                        textFormat: Text.PlainText
                                        text: model.subtext || ""
                                        font.pixelSize: 11
                                        color: root.isDark ? "#9AA0A6" : "#5F6368"
                                        elide: Text.ElideRight
                                    }
                                }

                                Text {
                                    visible: isCurrent || resultMouse.containsMouse
                                    text: "↵"
                                    font.pixelSize: 13
                                    color: root.isDark ? "#A8C7FA" : "#1A73E8"
                                }
                            }

                            MouseArea {
                                id: resultMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onEntered: krunnerResults.currentIndex = index
                                onClicked: {
                                    krunnerResults.model.run(krunnerResults.model.index(index, 0))
                                    root.expanded = false
                                }
                            }
                        }
                    }
                }
            }

            // App grid, 5 columns as on ChromeOS unless set otherwise (when not searching)
            GridView {
                id: appGrid
                Layout.fillWidth: true
                Layout.fillHeight: true
                visible: fullRoot.searchText.length === 0
                clip: true
                cellWidth: Math.floor(width / fullRoot.columns)
                cellHeight: 92
                model: root.appsModel

                QQC2.ScrollBar.vertical: QQC2.ScrollBar {
                    policy: QQC2.ScrollBar.AsNeeded
                }

                delegate: Item {
                    required property int index
                    required property var model
                    width: appGrid.cellWidth
                    height: appGrid.cellHeight

                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: 4
                        radius: 14
                        color: appMouse.containsMouse ? (root.isDark ? "#333538" : "#E1E6EC") : "transparent"

                        ColumnLayout {
                            anchors.centerIn: parent
                            width: parent.width - 10
                            spacing: 6

                            Kirigami.Icon {
                                Layout.alignment: Qt.AlignHCenter
                                Layout.preferredWidth: 44
                                Layout.preferredHeight: 44
                                source: model.decoration || "application-x-executable"
                            }

                            Text {
                                Layout.fillWidth: true
                                horizontalAlignment: Text.AlignHCenter
                                textFormat: Text.PlainText
                                text: model.display || ""
                                font.pixelSize: 11
                                color: root.isDark ? "#E3E3E3" : "#1F1F1F"
                                elide: Text.ElideRight
                                maximumLineCount: 1
                            }
                        }

                        MouseArea {
                            id: appMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            acceptedButtons: Qt.LeftButton | Qt.RightButton
                            cursorShape: Qt.PointingHandCursor
                            function openMenu(mouse) {
                                var pt = mapToItem(fullRoot, mouse.x, mouse.y)
                                appContextMenu.openFor(index, model.display || "", model.decoration || "application-x-executable", model.actionList || [], String(model.favoriteId || ""), pt.x, pt.y)
                            }
                            // A finger has no right button: held still, it opens the menu, and starts nothing
                            onPressAndHold: mouse => {
                                if (mouse.source !== Qt.MouseEventNotSynthesized) openMenu(mouse)
                                else mouse.accepted = false
                            }
                            onClicked: mouse => {
                                if (mouse.button === Qt.RightButton) {
                                    openMenu(mouse)
                                    return
                                }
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

        // ChromeOS-styled right-click context menu for app icons
        QQC2.Popup {
            id: appContextMenu
            parent: fullRoot
            modal: false
            focus: true
            closePolicy: QQC2.Popup.CloseOnEscape | QQC2.Popup.CloseOnPressOutside
            padding: 6
            width: 224

            property int targetIndex: -1
            property string targetName: ""
            property string targetIcon: ""
            property var targetActions: []
            property string targetLauncher: "" // "applications:app.desktop"
            readonly property bool targetPinned: shelfPins.launchers.indexOf(targetLauncher) !== -1
            property real anchorY: 0
            y: Math.max(8, Math.min(anchorY, fullRoot.height - implicitHeight - 8))

            function openFor(idx, name, icon, actionList, launcher, px, py) {
                targetLauncher = launcher
                targetIndex = idx
                targetName = name
                targetIcon = icon
                var clean = []
                if (actionList && actionList.length) {
                    for (var i = 0; i < actionList.length; i++) {
                        var act = actionList[i]
                        if (act && act.type !== "separator" && act.text) {
                            clean.push(act)
                        }
                    }
                }
                targetActions = clean
                x = Math.max(8, Math.min(px, fullRoot.width - width - 8))
                anchorY = py
                open()
            }

            background: Rectangle {
                radius: 16
                color: root.isDark ? "#282A2E" : "#FFFFFF"
                border.width: 1
                border.color: root.isDark ? "#3C4043" : "#DDE3EA"
            }

            contentItem: ColumnLayout {
                spacing: 2

                RowLayout {
                    Layout.fillWidth: true
                    Layout.leftMargin: 8
                    Layout.rightMargin: 8
                    Layout.topMargin: 4
                    Layout.bottomMargin: 4
                    spacing: 8

                    Kirigami.Icon {
                        Layout.preferredWidth: 18
                        Layout.preferredHeight: 18
                        source: appContextMenu.targetIcon
                    }
                    Text {
                        Layout.fillWidth: true
                        textFormat: Text.PlainText
                        text: appContextMenu.targetName
                        font.pixelSize: 12
                        font.weight: Font.Medium
                        color: root.isDark ? "#E3E3E3" : "#1F1F1F"
                        elide: Text.ElideRight
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 1
                    color: root.isDark ? "#3C4043" : "#E8EAED"
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 34
                    radius: 10
                    color: openMenuMouse.containsMouse ? (root.isDark ? "#394457" : "#E8F0FE") : "transparent"

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 10
                        anchors.rightMargin: 10
                        spacing: 10
                        Kirigami.Icon {
                            Layout.preferredWidth: 16
                            Layout.preferredHeight: 16
                            source: "system-run"
                        }
                        Text {
                            Layout.fillWidth: true
                            text: i18n("Open")
                            font.pixelSize: 12
                            font.weight: Font.Medium
                            color: root.isDark ? "#E3E3E3" : "#1F1F1F"
                        }
                    }

                    MouseArea {
                        id: openMenuMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (root.appsModel && appContextMenu.targetIndex >= 0) {
                                root.appsModel.trigger(appContextMenu.targetIndex, "", null)
                            }
                            appContextMenu.close()
                            root.expanded = false
                        }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 34
                    visible: appContextMenu.targetLauncher.startsWith("applications:")
                    radius: 10
                    color: pinMenuMouse.containsMouse ? (root.isDark ? "#333538" : "#E1E6EC") : "transparent"

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 10
                        anchors.rightMargin: 10
                        spacing: 10
                        Kirigami.Icon {
                            Layout.preferredWidth: 16
                            Layout.preferredHeight: 16
                            source: appContextMenu.targetPinned ? "window-unpin" : "window-pin"
                        }
                        Text {
                            Layout.fillWidth: true
                            text: appContextMenu.targetPinned ? i18n("Unpin from shelf") : i18n("Pin to shelf")
                            font.pixelSize: 12
                            color: root.isDark ? "#E3E3E3" : "#1F1F1F"
                            elide: Text.ElideRight
                        }
                    }

                    MouseArea {
                        id: pinMenuMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            shelfPins.requestPin(appContextMenu.targetLauncher, !appContextMenu.targetPinned)
                            appContextMenu.close()
                        }
                    }
                }

                Repeater {
                    model: appContextMenu.targetActions
                    delegate: Rectangle {
                        required property var modelData
                        Layout.fillWidth: true
                        Layout.preferredHeight: 34
                        radius: 10
                        color: actMouse.containsMouse ? (root.isDark ? "#333538" : "#E1E6EC") : "transparent"

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 10
                            spacing: 10
                            Kirigami.Icon {
                                Layout.preferredWidth: 16
                                Layout.preferredHeight: 16
                                source: modelData.icon || "application-x-executable"
                            }
                            Text {
                                Layout.fillWidth: true
                                textFormat: Text.PlainText
                                text: modelData.text || ""
                                font.pixelSize: 12
                                color: root.isDark ? "#E3E3E3" : "#1F1F1F"
                                elide: Text.ElideRight
                            }
                        }

                        MouseArea {
                            id: actMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (root.appsModel && appContextMenu.targetIndex >= 0) {
                                    root.appsModel.trigger(appContextMenu.targetIndex, modelData.actionId, modelData.actionArgument)
                                }
                                appContextMenu.close()
                                root.expanded = false
                            }
                        }
                    }
                }
            }
        }
    }
}
