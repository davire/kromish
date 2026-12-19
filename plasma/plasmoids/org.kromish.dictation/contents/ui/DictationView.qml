pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts

import org.kde.kirigami as Kirigami

import org.kromish.tray as Kromish

Item {
    id: viewRoot

    required property Kromish.DictationClient dictation
    property bool shown: false
    signal closeRequested()

    readonly property bool isStarting: dictation.daemonState === "starting"
    readonly property bool isRecording: dictation.daemonState === "recording"
    readonly property bool isTranscribing: dictation.daemonState === "transcribing"
    readonly property bool hasCapture: dictation.captureBackend !== "" && dictation.captureBackend !== "none"
    readonly property bool isReady: dictation.connected && dictation.engineAvailable && viewRoot.hasCapture
    readonly property bool hasNvmlMismatch: dictation.cudaStatus === "nvml_mismatch"
    readonly property bool hasError: dictation.errorMessage.length > 0 && dictation.errorMessage !== dictation.engineHint
    readonly property int desiredHeight: Math.max(280, Math.min(540, contentCol.implicitHeight + 28))

    onShownChanged: {
        if (shown) {
            dictation.connectToDaemon()
        }
    }

    ColumnLayout {
        id: contentCol
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        spacing: 10

        // Header
        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 1

                Text {
                    text: i18n("Dictation")
                    textFormat: Text.PlainText
                    font.pixelSize: 16
                    font.weight: Font.DemiBold
                    color: Kromish.Theme.text
                }

                Text {
                    text: viewRoot.dictation.connected
                          ? i18n("Tier %1 · %2", viewRoot.dictation.effectiveTier, viewRoot.dictation.captureBackend || i18n("no mic"))
                          : i18n("Local daemon offline")
                    textFormat: Text.PlainText
                    font.pixelSize: 11
                    color: Kromish.Theme.textMuted
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                }
            }

            Rectangle {
                implicitWidth: statusPillLabel.implicitWidth + 16
                implicitHeight: 24
                radius: 12
                color: viewRoot.isRecording
                       ? Kromish.Theme.danger
                       : (viewRoot.dictation.connected
                          ? (viewRoot.isReady ? Kromish.Theme.selection : Kromish.Theme.control)
                          : Kromish.Theme.control)

                Text {
                    id: statusPillLabel
                    anchors.centerIn: parent
                    text: viewRoot.isRecording
                          ? i18n("Listening")
                          : (viewRoot.isStarting
                             ? i18n("Starting…")
                             : (viewRoot.isTranscribing
                                ? i18n("Finishing…")
                                : (viewRoot.dictation.connected
                                   ? (viewRoot.isReady ? i18n("Ready") : i18n("Setup needed"))
                                   : i18n("Offline"))))
                    textFormat: Text.PlainText
                    font.pixelSize: 11
                    font.weight: Font.Medium
                    color: viewRoot.isRecording
                           ? Kromish.Theme.textInverse
                           : (viewRoot.dictation.connected && !viewRoot.isReady
                              ? Kromish.Theme.attention
                              : Kromish.Theme.text)
                }
            }
        }

        // Offline banner
        Rectangle {
            visible: !viewRoot.dictation.connected
            Layout.fillWidth: true
            implicitHeight: offlineRow.implicitHeight + 20
            radius: 14
            color: Kromish.Theme.card
            border.width: 1
            border.color: Kromish.Theme.outline

            RowLayout {
                id: offlineRow
                anchors.fill: parent
                anchors.margins: 10
                spacing: 8

                Text {
                    Layout.fillWidth: true
                    text: i18n("Start kromish-dictationd to enable PipeWire capture and tier detection.")
                    textFormat: Text.PlainText
                    wrapMode: Text.WordWrap
                    font.pixelSize: 12
                    color: Kromish.Theme.textSecondary
                }

                Rectangle {
                    implicitWidth: startDaemonLabel.implicitWidth + 20
                    implicitHeight: 30
                    radius: 15
                    color: startDaemonMouse.containsMouse ? Kromish.Theme.primaryHover : Kromish.Theme.primary

                    Text {
                        id: startDaemonLabel
                        anchors.centerIn: parent
                        text: i18n("Start daemon")
                        textFormat: Text.PlainText
                        font.pixelSize: 12
                        font.weight: Font.Medium
                        color: Kromish.Theme.primaryText
                    }

                    MouseArea {
                        id: startDaemonMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: viewRoot.dictation.startDaemon()
                    }
                }
            }
        }

        // NVML mismatch notice
        Rectangle {
            visible: viewRoot.dictation.connected && viewRoot.hasNvmlMismatch
            Layout.fillWidth: true
            implicitHeight: nvmlCol.implicitHeight + 16
            radius: 12
            color: Kromish.Theme.selection
            border.width: 1
            border.color: Kromish.Theme.attention

            ColumnLayout {
                id: nvmlCol
                anchors.fill: parent
                anchors.margins: 8
                spacing: 2

                Text {
                    Layout.fillWidth: true
                    text: i18n("CUDA unavailable — reboot required")
                    textFormat: Text.PlainText
                    font.pixelSize: 12
                    font.weight: Font.DemiBold
                    color: Kromish.Theme.text
                }

                Text {
                    Layout.fillWidth: true
                    text: viewRoot.dictation.tierReason
                    textFormat: Text.PlainText
                    wrapMode: Text.WordWrap
                    font.pixelSize: 11
                    color: Kromish.Theme.textSecondary
                }
            }
        }

        // Main Record / Stop + Language + Live RMS meter card
        Rectangle {
            visible: viewRoot.dictation.connected
            Layout.fillWidth: true
            implicitHeight: controlCol.implicitHeight + 20
            radius: 16
            color: Kromish.Theme.card
            border.width: 1
            border.color: Kromish.Theme.outline

            ColumnLayout {
                id: controlCol
                anchors.fill: parent
                anchors.margins: 10
                spacing: 10

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 38
                        radius: 19
                        color: viewRoot.isRecording
                               ? Kromish.Theme.danger
                               : (!viewRoot.isReady
                                  ? Kromish.Theme.control
                                  : (recordMouse.containsMouse ? Kromish.Theme.primaryHover : Kromish.Theme.primary))

                        RowLayout {
                            anchors.centerIn: parent
                            spacing: 6

                            Kirigami.Icon {
                                Layout.preferredWidth: 16
                                Layout.preferredHeight: 16
                                source: viewRoot.isRecording
                                        ? "media-playback-stop-symbolic"
                                        : (viewRoot.isReady ? "audio-input-microphone-symbolic" : "audio-input-microphone-muted-symbolic")
                                isMask: true
                                color: viewRoot.isRecording
                                       ? Kromish.Theme.textInverse
                                       : (!viewRoot.isReady ? Kromish.Theme.textDisabled : Kromish.Theme.primaryText)
                            }

                            Text {
                                text: viewRoot.isRecording
                                      ? i18n("Stop dictation")
                                      : (viewRoot.isStarting
                                         ? i18n("Starting engine…")
                                         : (viewRoot.isTranscribing
                                            ? i18n("Finishing…")
                                            : (!viewRoot.hasCapture
                                               ? i18n("No microphone tool")
                                               : (!viewRoot.dictation.engineAvailable
                                                  ? i18n("Engine not installed")
                                                  : i18n("Start dictation")))))
                                textFormat: Text.PlainText
                                font.pixelSize: 13
                                font.weight: Font.Medium
                                color: viewRoot.isRecording
                                       ? Kromish.Theme.textInverse
                                       : (!viewRoot.isReady ? Kromish.Theme.textDisabled : Kromish.Theme.primaryText)
                            }
                        }

                        MouseArea {
                            id: recordMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            enabled: viewRoot.isRecording || (viewRoot.isReady && !viewRoot.isTranscribing && !viewRoot.isStarting)
                            cursorShape: (viewRoot.isRecording || (viewRoot.isReady && !viewRoot.isTranscribing && !viewRoot.isStarting))
                                         ? Qt.PointingHandCursor
                                         : Qt.ArrowCursor
                            onClicked: {
                                // Close the popup so KWin immediately restores focus to the target text input
                                viewRoot.closeRequested()
                                viewRoot.dictation.toggle()
                            }
                        }
                    }

                    RowLayout {
                        spacing: 4

                        Repeater {
                            model: [
                                { code: "fr", label: "FR" },
                                { code: "en", label: "EN" },
                                { code: "auto", label: "Auto" }
                            ]

                            delegate: Rectangle {
                                id: langChip
                                required property var modelData
                                readonly property bool selected: viewRoot.dictation.language === modelData.code
                                implicitWidth: langText.implicitWidth + 16
                                implicitHeight: 34
                                radius: 17
                                color: selected
                                       ? Kromish.Theme.accent
                                       : (langMouse.containsMouse ? Kromish.Theme.controlHover : Kromish.Theme.control)

                                Text {
                                    id: langText
                                    anchors.centerIn: parent
                                    text: langChip.modelData.label
                                    textFormat: Text.PlainText
                                    font.pixelSize: 12
                                    font.weight: Font.Medium
                                    color: langChip.selected ? Kromish.Theme.accentText : Kromish.Theme.text
                                }

                                MouseArea {
                                    id: langMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: viewRoot.dictation.setLanguage(langChip.modelData.code)
                                }
                            }
                        }
                    }
                }

                // Live RMS meter (shown only when capture and engine are ready)
                Rectangle {
                    visible: viewRoot.isReady || viewRoot.isRecording
                    Layout.fillWidth: true
                    implicitHeight: 6
                    radius: 3
                    color: Kromish.Theme.control
                    clip: true

                    Rectangle {
                        anchors.left: parent.left
                        anchors.top: parent.top
                        anchors.bottom: parent.bottom
                        width: Math.max(0, Math.min(parent.width, parent.width * viewRoot.dictation.micLevel))
                        radius: 3
                        color: viewRoot.isRecording ? Kromish.Theme.danger : Kromish.Theme.primary
                        Behavior on width { NumberAnimation { duration: 70 } }
                    }
                }
            }
        }

        // Engine & Hardware tier card
        Rectangle {
            visible: viewRoot.dictation.connected
            Layout.fillWidth: true
            implicitHeight: engineCol.implicitHeight + 20
            radius: 14
            color: Kromish.Theme.card
            border.width: 1
            border.color: Kromish.Theme.outline

            ColumnLayout {
                id: engineCol
                anchors.fill: parent
                anchors.margins: 10
                spacing: 6

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    Text {
                        Layout.fillWidth: true
                        text: viewRoot.dictation.engineName || i18n("No engine selected")
                        textFormat: Text.PlainText
                        font.pixelSize: 12
                        font.weight: Font.DemiBold
                        color: Kromish.Theme.text
                        elide: Text.ElideRight
                    }

                    Text {
                        text: viewRoot.dictation.engineAvailable ? i18n("Ready") : i18n("Not installed")
                        textFormat: Text.PlainText
                        font.pixelSize: 11
                        font.weight: Font.Medium
                        color: viewRoot.dictation.engineAvailable ? Kromish.Theme.success : Kromish.Theme.attention
                    }
                }

                Text {
                    visible: !viewRoot.dictation.engineAvailable && viewRoot.dictation.engineHint.length > 0 && !viewRoot.dictation.installing
                    Layout.fillWidth: true
                    text: viewRoot.dictation.engineHint
                    textFormat: Text.PlainText
                    wrapMode: Text.WordWrap
                    font.pixelSize: 11
                    color: Kromish.Theme.textMuted
                }

                // One-click download & install for supported native engines
                Rectangle {
                    visible: !viewRoot.dictation.engineAvailable && viewRoot.dictation.engineCanInstall && !viewRoot.dictation.installing
                    Layout.fillWidth: true
                    implicitHeight: 32
                    radius: 16
                    color: installMouse.containsMouse ? Kromish.Theme.primaryHover : Kromish.Theme.primary

                    Text {
                        anchors.centerIn: parent
                        text: viewRoot.dictation.engineInstallSize.length > 0
                              ? i18n("Download & install (%1)", viewRoot.dictation.engineInstallSize)
                              : i18n("Download & install")
                        textFormat: Text.PlainText
                        font.pixelSize: 12
                        font.weight: Font.Medium
                        color: Kromish.Theme.primaryText
                    }

                    MouseArea {
                        id: installMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: viewRoot.dictation.installEngine(viewRoot.dictation.engineId)
                    }
                }

                // Download progress bar
                ColumnLayout {
                    visible: viewRoot.dictation.installing
                    Layout.fillWidth: true
                    spacing: 4

                    RowLayout {
                        Layout.fillWidth: true

                        Text {
                            Layout.fillWidth: true
                            text: viewRoot.dictation.installMessage || i18n("Downloading…")
                            textFormat: Text.PlainText
                            elide: Text.ElideRight
                            font.pixelSize: 11
                            color: Kromish.Theme.textSecondary
                        }

                        Text {
                            text: viewRoot.dictation.installProgress + "%"
                            textFormat: Text.PlainText
                            font.pixelSize: 11
                            font.weight: Font.Medium
                            color: Kromish.Theme.primary
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 6
                        radius: 3
                        color: Kromish.Theme.control
                        clip: true

                        Rectangle {
                            anchors.left: parent.left
                            anchors.top: parent.top
                            anchors.bottom: parent.bottom
                            width: Math.max(0, Math.min(parent.width, parent.width * (viewRoot.dictation.installProgress / 100.0)))
                            radius: 3
                            color: Kromish.Theme.primary
                            Behavior on width { NumberAnimation { duration: 120 } }
                        }
                    }
                }

                // Tier selector chips
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 4

                    Repeater {
                        model: [
                            { mode: "auto", label: i18n("Auto") },
                            { mode: "0", label: "T0" },
                            { mode: "1", label: "T1" },
                            { mode: "2", label: "T2" },
                            { mode: "3", label: "T3" }
                        ]

                        delegate: Rectangle {
                            id: tierChip
                            required property var modelData
                            readonly property bool selected: viewRoot.dictation.tierMode === modelData.mode
                            Layout.fillWidth: true
                            implicitHeight: 26
                            radius: 13
                            color: selected
                                   ? Kromish.Theme.accent
                                   : (tierMouse.containsMouse ? Kromish.Theme.controlHover : Kromish.Theme.control)

                            Text {
                                anchors.centerIn: parent
                                text: tierChip.modelData.label
                                textFormat: Text.PlainText
                                font.pixelSize: 11
                                font.weight: Font.Medium
                                color: tierChip.selected ? Kromish.Theme.accentText : Kromish.Theme.textSecondary
                            }

                            MouseArea {
                                id: tierMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: viewRoot.dictation.setTierMode(tierChip.modelData.mode)
                            }
                        }
                    }
                }

                // Engine picker for the active tier (no CLI needed to switch or download models)
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 4

                    Repeater {
                        model: {
                            var list = viewRoot.dictation.engines || []
                            var out = []
                            var targetTier = viewRoot.dictation.effectiveTier
                            for (var i = 0; i < list.length; i++) {
                                if (list[i].tier === targetTier) {
                                    out.push(list[i])
                                }
                            }
                            return out
                        }

                        delegate: Rectangle {
                            id: engineRow
                            required property var modelData
                            readonly property bool selected: viewRoot.dictation.engineId === modelData.id
                            Layout.fillWidth: true
                            implicitHeight: 28
                            radius: 10
                            color: selected
                                   ? Kromish.Theme.selection
                                   : (engineRowMouse.containsMouse ? Kromish.Theme.controlHover : Kromish.Theme.field)
                            border.width: 1
                            border.color: selected ? Kromish.Theme.primary : Kromish.Theme.outline

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 10
                                anchors.rightMargin: 10
                                spacing: 6

                                Rectangle {
                                    width: 7
                                    height: 7
                                    radius: 4
                                    color: engineRow.modelData.available ? Kromish.Theme.success : Kromish.Theme.inactive
                                }

                                Text {
                                    Layout.fillWidth: true
                                    text: engineRow.modelData.name
                                    textFormat: Text.PlainText
                                    elide: Text.ElideRight
                                    font.pixelSize: 11
                                    font.weight: engineRow.selected ? Font.DemiBold : Font.Normal
                                    color: engineRow.selected ? Kromish.Theme.text : Kromish.Theme.textSecondary
                                }

                                Text {
                                    visible: !engineRow.modelData.available && engineRow.modelData.install_size_hint && engineRow.modelData.install_size_hint.length > 0
                                    text: engineRow.modelData.install_size_hint
                                    textFormat: Text.PlainText
                                    font.pixelSize: 10
                                    color: Kromish.Theme.textMuted
                                }
                            }

                            MouseArea {
                                id: engineRowMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: viewRoot.dictation.setEngine(engineRow.modelData.id)
                            }
                        }
                    }
                }

                // Injection backend & Auto-inject toggle
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    Text {
                        Layout.fillWidth: true
                        text: i18n("Injection: %1", viewRoot.dictation.injectionBackend || "none")
                        textFormat: Text.PlainText
                        font.pixelSize: 11
                        color: Kromish.Theme.textMuted
                    }

                    Rectangle {
                        implicitWidth: autoInjectText.implicitWidth + 14
                        implicitHeight: 22
                        radius: 11
                        color: viewRoot.dictation.autoInject ? Kromish.Theme.selection : Kromish.Theme.control

                        Text {
                            id: autoInjectText
                            anchors.centerIn: parent
                            text: viewRoot.dictation.autoInject ? i18n("Auto-type ON") : i18n("Auto-type OFF")
                            textFormat: Text.PlainText
                            font.pixelSize: 11
                            color: viewRoot.dictation.autoInject ? Kromish.Theme.primary : Kromish.Theme.textMuted
                        }

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: viewRoot.dictation.setAutoInject(!viewRoot.dictation.autoInject)
                        }
                    }
                }
            }
        }

        // What was heard: the only place to read it when the text is not typed for the user,
        // and where the words still changing show (greyed) before they are final.
        Rectangle {
            visible: heardText.text.length > 0 || changingText.text.length > 0
            Layout.fillWidth: true
            implicitHeight: heardColumn.implicitHeight + 16
            radius: 12
            color: Kromish.Theme.card

            ColumnLayout {
                id: heardColumn
                anchors.fill: parent
                anchors.margins: 8
                spacing: 4

                Text {
                    text: viewRoot.dictation.autoInject ? i18n("Heard") : i18n("Heard (not typed: select to copy)")
                    textFormat: Text.PlainText
                    font.pixelSize: 11
                    color: Kromish.Theme.textMuted
                }

                TextEdit {
                    id: heardText
                    Layout.fillWidth: true
                    Layout.maximumHeight: 96
                    clip: true
                    readOnly: true
                    selectByMouse: true
                    textFormat: TextEdit.PlainText
                    wrapMode: TextEdit.Wrap
                    font.pixelSize: 12
                    visible: text.length > 0
                    text: viewRoot.dictation.lastTranscript
                    color: Kromish.Theme.text
                    selectionColor: Kromish.Theme.accent
                    selectedTextColor: Kromish.Theme.accentText
                }

                // The words the engine may still change: grey, until they join the text above
                Text {
                    id: changingText
                    Layout.fillWidth: true
                    visible: text.length > 0
                    text: viewRoot.dictation.partialTranscript
                    textFormat: Text.PlainText
                    wrapMode: Text.Wrap
                    maximumLineCount: 2
                    elide: Text.ElideLeft
                    font.pixelSize: 12
                    font.italic: true
                    color: Kromish.Theme.textMuted
                }
            }
        }

        // Error card
        Rectangle {
            visible: viewRoot.hasError
            Layout.fillWidth: true
            implicitHeight: errText.implicitHeight + 16
            radius: 12
            color: Kromish.Theme.card
            border.width: 1
            border.color: Kromish.Theme.danger

            Text {
                id: errText
                anchors.fill: parent
                anchors.margins: 8
                text: viewRoot.dictation.errorMessage
                textFormat: Text.PlainText
                wrapMode: Text.WordWrap
                font.pixelSize: 11
                color: Kromish.Theme.danger
            }
        }

        // Tech Glossary Hook card
        Rectangle {
            visible: viewRoot.dictation.connected
            Layout.fillWidth: true
            implicitHeight: glossaryCol.implicitHeight + 18
            radius: 14
            color: Kromish.Theme.card
            border.width: 1
            border.color: Kromish.Theme.outline

            ColumnLayout {
                id: glossaryCol
                anchors.fill: parent
                anchors.margins: 9
                spacing: 6

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    Text {
                        Layout.fillWidth: true
                        text: i18n("Tech glossary (%1 terms)", viewRoot.dictation.glossaryTerms.length)
                        textFormat: Text.PlainText
                        font.pixelSize: 12
                        font.weight: Font.DemiBold
                        color: Kromish.Theme.text
                    }

                    Rectangle {
                        implicitWidth: editGlossaryText.implicitWidth + 14
                        implicitHeight: 24
                        radius: 12
                        color: editGlossaryMouse.containsMouse ? Kromish.Theme.controlHover : Kromish.Theme.control

                        Text {
                            id: editGlossaryText
                            anchors.centerIn: parent
                            text: i18n("Edit JSON")
                            textFormat: Text.PlainText
                            font.pixelSize: 11
                            color: Kromish.Theme.text
                        }

                        MouseArea {
                            id: editGlossaryMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: viewRoot.dictation.openGlossaryFile()
                        }
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 30
                        radius: 15
                        color: Kromish.Theme.field
                        border.width: 1
                        border.color: newTermInput.activeFocus ? Kromish.Theme.primary : Kromish.Theme.outline

                        TextInput {
                            id: newTermInput
                            anchors.fill: parent
                            anchors.leftMargin: 12
                            anchors.rightMargin: 12
                            verticalAlignment: TextInput.AlignVCenter
                            font.pixelSize: 12
                            color: Kromish.Theme.text
                            clip: true
                            onAccepted: {
                                var term = newTermInput.text.trim()
                                if (!term) return
                                var updated = viewRoot.dictation.glossaryTerms.slice()
                                if (updated.indexOf(term) === -1) {
                                    updated.push(term)
                                    viewRoot.dictation.saveGlossary(updated, viewRoot.dictation.glossaryReplacements)
                                }
                                newTermInput.text = ""
                            }

                            Text {
                                anchors.fill: parent
                                verticalAlignment: Text.AlignVCenter
                                visible: !newTermInput.text && !newTermInput.activeFocus
                                text: i18n("Add technical term…")
                                textFormat: Text.PlainText
                                font.pixelSize: 12
                                color: Kromish.Theme.textMuted
                            }
                        }
                    }

                    Rectangle {
                        implicitWidth: addTermText.implicitWidth + 16
                        implicitHeight: 30
                        radius: 15
                        color: addTermMouse.containsMouse ? Kromish.Theme.primaryHover : Kromish.Theme.primary

                        Text {
                            id: addTermText
                            anchors.centerIn: parent
                            text: i18n("Add")
                            textFormat: Text.PlainText
                            font.pixelSize: 12
                            font.weight: Font.Medium
                            color: Kromish.Theme.primaryText
                        }

                        MouseArea {
                            id: addTermMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                var term = newTermInput.text.trim()
                                if (!term) return
                                var updated = viewRoot.dictation.glossaryTerms.slice()
                                if (updated.indexOf(term) === -1) {
                                    updated.push(term)
                                    viewRoot.dictation.saveGlossary(updated, viewRoot.dictation.glossaryReplacements)
                                }
                                newTermInput.text = ""
                            }
                        }
                    }
                }
            }
        }
    }
}
