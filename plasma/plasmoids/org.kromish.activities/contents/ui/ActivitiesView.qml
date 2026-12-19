pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts

import org.kde.kirigami as Kirigami

import org.kromish.tray as Kromish

Item {
    id: actRoot

    required property var activityModel
    required property string currentActivityId
    required property bool showActivityName
    property bool shown: false
    signal closeRequested()
    signal toggleShowNameRequested()
    signal activateIndex(int idx)

    property bool creating: false
    property string editingId: ""
    property string confirmingDeleteId: ""
    property int selectedIndex: 0
    property int knownCount: 1

    readonly property int desiredHeight: {
        var margins = 28
        var headerH = 44
        var createH = creating ? 48 : 0
        var rowsH = Math.max(1, knownCount) * 76
        var total = margins + headerH + 10 + createH + rowsH + 4
        return Math.max(200, Math.min(440, total))
    }

    onShownChanged: {
        if (shown) {
            creating = false
            createInput.text = ""
            editingId = ""
            confirmingDeleteId = ""
            keyScope.forceActiveFocus()
        } else {
            creating = false
            createInput.text = ""
            editingId = ""
            confirmingDeleteId = ""
        }
    }

    function submitCreate() {
        var trimmed = createInput.text.trim()
        if (!trimmed) return
        activityModel.addActivity(trimmed, function(newId) {
            if (newId) activityModel.setCurrentActivity(newId, function() {})
        })
        createInput.text = ""
        creating = false
        keyScope.forceActiveFocus()
    }

    function activateSelected() {
        if (activitiesList.count <= 0) return
        var idx = Math.max(0, Math.min(selectedIndex, activitiesList.count - 1))
        activateIndex(idx)
    }

    FocusScope {
        id: keyScope
        anchors.fill: parent
        focus: true

        Keys.onUpPressed: function(event) {
            if (actRoot.editingId || actRoot.creating || activitiesList.count <= 0) return
            actRoot.selectedIndex = (actRoot.selectedIndex - 1 + activitiesList.count) % activitiesList.count
            activitiesList.positionViewAtIndex(actRoot.selectedIndex, ListView.Contain)
            event.accepted = true
        }
        Keys.onDownPressed: function(event) {
            if (actRoot.editingId || actRoot.creating || activitiesList.count <= 0) return
            actRoot.selectedIndex = (actRoot.selectedIndex + 1) % activitiesList.count
            activitiesList.positionViewAtIndex(actRoot.selectedIndex, ListView.Contain)
            event.accepted = true
        }
        Keys.onReturnPressed: function(event) {
            if (actRoot.editingId || actRoot.creating) return
            actRoot.activateSelected()
            event.accepted = true
        }
        Keys.onEnterPressed: function(event) {
            if (actRoot.editingId || actRoot.creating) return
            actRoot.activateSelected()
            event.accepted = true
        }
        Keys.onEscapePressed: function(event) {
            if (actRoot.creating) {
                createInput.text = ""
                actRoot.creating = false
            } else if (actRoot.editingId) {
                actRoot.editingId = ""
            } else {
                actRoot.closeRequested()
            }
            event.accepted = true
        }

        ColumnLayout {
            anchors.fill: parent
            spacing: 10

            // Header
            RowLayout {
                Layout.fillWidth: true
                spacing: 6

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 1

                    Text {
                        Layout.fillWidth: true
                        text: i18n("Activities")
                        font.pixelSize: 16
                        font.weight: Font.Medium
                        color: Kromish.Theme.text
                    }

                    Text {
                        Layout.fillWidth: true
                        text: activitiesList.count > 1
                              ? i18np("%1 activity · Meta+A / Meta+Q", "%1 activities · Meta+A / Meta+Q", activitiesList.count)
                              : i18np("%1 activity · Meta+A / Meta+Q", "%1 activities · Meta+A / Meta+Q", 1)
                        font.pixelSize: 11
                        color: Kromish.Theme.textMuted
                    }
                }

                // Pill display toggle (Icon only vs Icon + Name)
                Rectangle {
                    Layout.preferredWidth: 30
                    Layout.preferredHeight: 30
                    radius: 15
                    color: actRoot.showActivityName
                           ? (modeMouse.containsMouse ? Kromish.Theme.controlHover : Kromish.Theme.control)
                           : Kromish.Theme.accent

                    Behavior on color { ColorAnimation { duration: 120 } }

                    Text {
                        anchors.centerIn: parent
                        text: actRoot.showActivityName ? "Aa" : "•"
                        font.pixelSize: 11
                        font.weight: Font.DemiBold
                        color: actRoot.showActivityName ? Kromish.Theme.text : Kromish.Theme.accentText
                    }

                    MouseArea {
                        id: modeMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: actRoot.toggleShowNameRequested()
                    }
                }

                // "+ New" button
                Rectangle {
                    Layout.preferredWidth: newRow.implicitWidth + 18
                    Layout.preferredHeight: 30
                    radius: 15
                    color: actRoot.creating
                           ? Kromish.Theme.accent
                           : (newMouse.containsMouse ? Kromish.Theme.controlHover : Kromish.Theme.control)

                    Behavior on color { ColorAnimation { duration: 120 } }

                    RowLayout {
                        id: newRow
                        anchors.centerIn: parent
                        spacing: 5

                        Kirigami.Icon {
                            Layout.preferredWidth: 14
                            Layout.preferredHeight: 14
                            source: actRoot.creating ? "window-close" : "list-add"
                            isMask: true
                            color: actRoot.creating ? Kromish.Theme.accentText : Kromish.Theme.text
                        }

                        Text {
                            text: actRoot.creating ? i18n("Cancel") : i18n("New")
                            font.pixelSize: 12
                            font.weight: Font.Medium
                            color: actRoot.creating ? Kromish.Theme.accentText : Kromish.Theme.text
                        }
                    }

                    MouseArea {
                        id: newMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            actRoot.creating = !actRoot.creating
                            actRoot.editingId = ""
                            actRoot.confirmingDeleteId = ""
                            if (actRoot.creating) createInput.forceActiveFocus()
                            else {
                                createInput.text = ""
                                keyScope.forceActiveFocus()
                            }
                        }
                    }
                }
            }

            // Inline activity creation bar
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 38
                visible: actRoot.creating
                radius: 12
                color: Kromish.Theme.field
                border.width: 1
                border.color: createInput.activeFocus ? Kromish.Theme.primary : Kromish.Theme.outline

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 12
                    anchors.rightMargin: 6
                    spacing: 6

                    TextInput {
                        id: createInput
                        Layout.fillWidth: true
                        font.pixelSize: 13
                        color: Kromish.Theme.text
                        clip: true
                        verticalAlignment: TextInput.AlignVCenter
                        onAccepted: actRoot.submitCreate()
                        Keys.onEscapePressed: {
                            text = ""
                            actRoot.creating = false
                            keyScope.forceActiveFocus()
                        }

                        Text {
                            anchors.fill: parent
                            verticalAlignment: Text.AlignVCenter
                            text: i18n("Name of the new activity…")
                            font.pixelSize: 13
                            color: Kromish.Theme.textMuted
                            visible: !createInput.text
                        }
                    }

                    Rectangle {
                        Layout.preferredWidth: createBtnText.implicitWidth + 18
                        Layout.preferredHeight: 26
                        radius: 13
                        readonly property bool canCreate: createInput.text.trim().length > 0
                        color: canCreate
                               ? (createBtnMouse.containsMouse ? Kromish.Theme.primaryHover : Kromish.Theme.primary)
                               : Kromish.Theme.control

                        Text {
                            id: createBtnText
                            anchors.centerIn: parent
                            text: i18n("Create")
                            font.pixelSize: 12
                            font.weight: Font.Medium
                            color: parent.canCreate ? Kromish.Theme.primaryText : Kromish.Theme.textDisabled
                        }

                        MouseArea {
                            id: createBtnMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            enabled: parent.canCreate
                            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                            onClicked: actRoot.submitCreate()
                        }
                    }
                }
            }

            // Activities list
            ListView {
                id: activitiesList
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                spacing: 8
                model: actRoot.activityModel
                onCountChanged: actRoot.knownCount = count

                delegate: Rectangle {
                    id: card

                    required property string id
                    required property string name
                    required property string iconSource
                    required property string background
                    required property string description
                    required property int index

                    readonly property bool isCurrent: card.id === actRoot.currentActivityId
                    readonly property bool isSelected: card.index === actRoot.selectedIndex
                    readonly property bool isEditing: actRoot.editingId === card.id
                    readonly property bool isConfirmingDelete: actRoot.confirmingDeleteId === card.id
                    readonly property bool hovered: cardMouse.containsMouse || renameMouse.containsMouse || deleteMouse.containsMouse

                    function activate() {
                        actRoot.confirmingDeleteId = ""
                        if (!card.isCurrent) {
                            actRoot.activityModel.setCurrentActivity(card.id, function() {})
                        }
                        actRoot.closeRequested()
                    }

                    Connections {
                        target: actRoot
                        function onActivateIndex(idx) {
                            if (card.index === idx) card.activate()
                        }
                        function onShownChanged() {
                            if (actRoot.shown && card.isCurrent) {
                                actRoot.selectedIndex = card.index
                            }
                        }
                    }

                    width: activitiesList.width
                    height: 68
                    radius: 14
                    color: card.isCurrent
                           ? Kromish.Theme.accent
                           : (card.hovered ? Kromish.Theme.controlHover : Kromish.Theme.card)
                    border.width: card.isSelected ? 2 : (card.isCurrent ? 0 : 1)
                    border.color: card.isSelected
                                  ? Kromish.Theme.primary
                                  : (card.isCurrent ? "transparent" : Kromish.Theme.outline)

                    Behavior on color { ColorAnimation { duration: 120 } }

                    MouseArea {
                        id: cardMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        enabled: !card.isEditing
                        cursorShape: Qt.PointingHandCursor
                        onClicked: card.activate()
                    }

                    RowLayout {
                        anchors.fill: parent
                        anchors.margins: 10
                        spacing: 12

                        // Wallpaper / color thumbnail preview
                        Rectangle {
                            Layout.preferredWidth: 64
                            Layout.preferredHeight: 48
                            radius: 10
                            clip: true
                            color: (card.background && card.background[0] === "#")
                                   ? card.background
                                   : Kromish.Theme.control

                            Image {
                                id: wallpaperThumb
                                anchors.fill: parent
                                visible: Boolean(card.background) && card.background[0] !== "#" && status === Image.Ready
                                source: (card.background && card.background[0] !== "#")
                                        ? ("image://wallpaperthumbnail/" + card.background)
                                        : ""
                                fillMode: Image.PreserveAspectCrop
                                asynchronous: true
                                sourceSize: Qt.size(128, 96)
                            }

                            Kirigami.Icon {
                                anchors.centerIn: parent
                                width: 24
                                height: 24
                                visible: !wallpaperThumb.visible
                                source: card.iconSource || "activities"
                            }

                            Rectangle {
                                anchors.right: parent.right
                                anchors.bottom: parent.bottom
                                anchors.margins: 3
                                width: 18
                                height: 18
                                radius: 9
                                visible: wallpaperThumb.visible && Boolean(card.iconSource)
                                color: Kromish.Theme.surface

                                Kirigami.Icon {
                                    anchors.centerIn: parent
                                    width: 12
                                    height: 12
                                    source: card.iconSource
                                }
                            }
                        }

                        // Name + status/description
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2

                            Text {
                                Layout.fillWidth: true
                                visible: !card.isEditing
                                text: card.name
                                elide: Text.ElideRight
                                font.pixelSize: 13
                                font.weight: card.isCurrent ? Font.DemiBold : Font.Medium
                                color: card.isCurrent ? Kromish.Theme.accentText : Kromish.Theme.text
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 26
                                visible: card.isEditing
                                radius: 8
                                color: Kromish.Theme.field
                                border.width: 1
                                border.color: Kromish.Theme.primary

                                TextInput {
                                    id: renameInput
                                    anchors.fill: parent
                                    anchors.leftMargin: 8
                                    anchors.rightMargin: 8
                                    font.pixelSize: 12
                                    color: Kromish.Theme.text
                                    verticalAlignment: TextInput.AlignVCenter
                                    clip: true
                                    onAccepted: {
                                        var trimmed = text.trim()
                                        if (trimmed && trimmed !== card.name) {
                                            actRoot.activityModel.setActivityName(card.id, trimmed, function() {})
                                        }
                                        actRoot.editingId = ""
                                        keyScope.forceActiveFocus()
                                    }
                                    Keys.onEscapePressed: {
                                        actRoot.editingId = ""
                                        keyScope.forceActiveFocus()
                                    }
                                }
                            }

                            Text {
                                Layout.fillWidth: true
                                visible: !card.isEditing
                                elide: Text.ElideRight
                                font.pixelSize: 11
                                color: card.isCurrent ? Kromish.Theme.accentText : Kromish.Theme.textMuted
                                opacity: card.isCurrent ? 0.85 : 1.0
                                text: {
                                    if (card.description) return card.description
                                    return card.isCurrent ? i18n("Current activity") : i18n("Click to switch")
                                }
                            }
                        }

                        // Right-side actions (hover) or current check
                        RowLayout {
                            spacing: 4

                            Rectangle {
                                Layout.preferredWidth: 28
                                Layout.preferredHeight: 28
                                radius: 14
                                visible: card.hovered && !card.isEditing && !card.isConfirmingDelete
                                color: renameMouse.containsMouse
                                       ? (card.isCurrent ? Kromish.Theme.surface : Kromish.Theme.controlHover)
                                       : "transparent"

                                Kirigami.Icon {
                                    anchors.centerIn: parent
                                    width: 15
                                    height: 15
                                    source: "edit-rename"
                                    isMask: true
                                    color: card.isCurrent && !renameMouse.containsMouse
                                           ? Kromish.Theme.accentText
                                           : Kromish.Theme.textSecondary
                                }

                                MouseArea {
                                    id: renameMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        actRoot.confirmingDeleteId = ""
                                        actRoot.creating = false
                                        actRoot.editingId = card.id
                                        renameInput.text = card.name
                                        renameInput.forceActiveFocus()
                                        renameInput.selectAll()
                                    }
                                }
                            }

                            Rectangle {
                                Layout.preferredWidth: card.isConfirmingDelete ? confirmDelText.implicitWidth + 14 : 28
                                Layout.preferredHeight: 28
                                radius: 14
                                visible: activitiesList.count > 1 && !card.isCurrent && !card.isEditing && (card.hovered || card.isConfirmingDelete)
                                color: card.isConfirmingDelete
                                       ? Kromish.Theme.danger
                                       : (deleteMouse.containsMouse ? Kromish.Theme.controlHover : "transparent")

                                Kirigami.Icon {
                                    anchors.centerIn: parent
                                    width: 15
                                    height: 15
                                    visible: !card.isConfirmingDelete
                                    source: "edit-delete"
                                    isMask: true
                                    color: deleteMouse.containsMouse ? Kromish.Theme.danger : Kromish.Theme.textSecondary
                                }

                                Text {
                                    id: confirmDelText
                                    anchors.centerIn: parent
                                    visible: card.isConfirmingDelete
                                    text: i18n("Delete?")
                                    font.pixelSize: 11
                                    font.weight: Font.Medium
                                    color: Kromish.Theme.textInverse
                                }

                                MouseArea {
                                    id: deleteMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        if (!card.isConfirmingDelete) {
                                            actRoot.confirmingDeleteId = card.id
                                        } else {
                                            actRoot.activityModel.removeActivity(card.id, function() {})
                                            actRoot.confirmingDeleteId = ""
                                        }
                                    }
                                }
                            }

                            Kirigami.Icon {
                                Layout.preferredWidth: 16
                                Layout.preferredHeight: 16
                                visible: card.isCurrent && !card.hovered && !card.isEditing
                                source: "checkmark"
                                isMask: true
                                color: Kromish.Theme.accentText
                            }
                        }
                    }
                }
            }
        }
    }
}
