pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts

import org.kromish.tray as Kromish

// The view of the dictation, in the manner of the quick settings: one large action, plain words,
// filled cards without frames. What is rarely touched (the engine, the vocabulary) stays folded.
Item {
    id: viewRoot

    required property Kromish.DictationClient dictation
    property bool shown: false
    signal closeRequested()
    signal configureRequested()

    readonly property bool isStarting: dictation.daemonState === "starting"
    readonly property bool isRecording: dictation.daemonState === "recording"
    readonly property bool isTranscribing: dictation.daemonState === "transcribing"
    readonly property bool hasCapture: dictation.captureBackend !== "" && dictation.captureBackend !== "none"
    readonly property bool isReady: dictation.connected && dictation.engineAvailable && viewRoot.hasCapture
    readonly property bool canToggle: isRecording || (isReady && !isTranscribing && !isStarting)
    readonly property bool hasNvmlMismatch: dictation.cudaStatus === "nvml_mismatch"
    readonly property bool hasError: dictation.errorMessage.length > 0 && dictation.errorMessage !== dictation.engineHint
    readonly property int desiredHeight: Math.min(620, contentCol.implicitHeight + 28)

    // The folded part that is open: "engine", "vocabulary" or none. An engine that is not
    // installed opens its own part: that is where it is installed or changed.
    property string openPart: ""
    readonly property string shownPart: openPart === "" && dictation.connected && !dictation.engineAvailable ? "engine" : openPart

    readonly property string statusLine: {
        if (!dictation.connected) return i18n("The dictation service is not running")
        if (isRecording) return i18n("Listening…")
        if (isStarting) return i18n("Loading the engine…")
        if (isTranscribing) return i18n("Finishing…")
        if (!hasCapture) return i18n("No microphone tool")
        if (!dictation.engineAvailable) return i18n("Engine not installed")
        return i18n("Ready")
    }

    onShownChanged: {
        if (shown) {
            dictation.connectToDaemon()
        } else {
            openPart = ""
        }
    }

    function addTerm() {
        var term = newTermInput.text.trim()
        if (!term) return
        var updated = dictation.glossaryTerms.slice()
        if (updated.indexOf(term) === -1) {
            updated.push(term)
            dictation.saveGlossary(updated, dictation.glossaryReplacements)
        }
        newTermInput.text = ""
    }

    // A rounded choice among a few, as the power profiles of the quick settings
    component Chip: Rectangle {
        id: chip
        property string label
        property bool selected: false
        signal chosen()

        Layout.fillWidth: true
        Layout.preferredWidth: 1 // side by side, chips share the width equally
        implicitWidth: chipLabel.implicitWidth + 20
        implicitHeight: Kromish.Theme.hit(32)
        radius: height / 2
        color: selected ? Kromish.Theme.accent : (chipMouse.containsMouse ? Kromish.Theme.controlHover : Kromish.Theme.control)

        Text {
            id: chipLabel
            anchors.centerIn: parent
            width: Math.min(implicitWidth, parent.width - 8)
            elide: Text.ElideRight
            text: chip.label
            textFormat: Text.PlainText
            font.pixelSize: 12
            font.weight: Font.Medium
            color: chip.selected ? Kromish.Theme.accentText : Kromish.Theme.text
        }

        MouseArea {
            id: chipMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: chip.chosen()
        }
    }

    // A filled button of the accent colour
    component FilledButton: Rectangle {
        id: button
        property string label
        signal pressed()

        implicitWidth: buttonLabel.implicitWidth + 28
        implicitHeight: Kromish.Theme.hit(32)
        radius: height / 2
        color: buttonMouse.containsMouse ? Kromish.Theme.primaryHover : Kromish.Theme.primary

        Text {
            id: buttonLabel
            anchors.centerIn: parent
            text: button.label
            textFormat: Text.PlainText
            font.pixelSize: 12
            font.weight: Font.Medium
            color: Kromish.Theme.primaryText
        }

        MouseArea {
            id: buttonMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: button.pressed()
        }
    }

    // A row of the settings card that unfolds what is under it
    component FoldRow: Rectangle {
        id: fold
        property string title
        property string detail
        property color detailColor: Kromish.Theme.textMuted
        property bool open: false
        signal toggled()

        Layout.fillWidth: true
        implicitHeight: Kromish.Theme.hit(40)
        radius: 12
        color: foldMouse.containsMouse ? Kromish.Theme.hover : "transparent"

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 10
            anchors.rightMargin: 10
            spacing: 8

            Text {
                text: fold.title
                textFormat: Text.PlainText
                font.pixelSize: 13
                color: Kromish.Theme.text
            }

            Text {
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignRight
                elide: Text.ElideRight
                text: fold.detail
                textFormat: Text.PlainText
                font.pixelSize: 12
                color: fold.detailColor
            }

            Canvas {
                Layout.preferredWidth: 12
                Layout.preferredHeight: 12
                rotation: fold.open ? 180 : 0
                readonly property color stroke: Kromish.Theme.textSecondary
                onStrokeChanged: requestPaint()
                onPaint: {
                    var ctx = getContext("2d")
                    ctx.reset()
                    ctx.strokeStyle = stroke
                    ctx.lineWidth = 1.6
                    ctx.lineCap = "round"
                    ctx.lineJoin = "round"
                    ctx.beginPath()
                    ctx.moveTo(2.5, 4.5)
                    ctx.lineTo(6, 8)
                    ctx.lineTo(9.5, 4.5)
                    ctx.stroke()
                }
                Behavior on rotation { NumberAnimation { duration: 120 } }
            }
        }

        MouseArea {
            id: foldMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: fold.toggled()
        }
    }

    ColumnLayout {
        id: contentCol
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        spacing: 10

        // Title, and in one line where the dictation stands
        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: 4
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
                    Layout.fillWidth: true
                    text: viewRoot.statusLine
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    font.pixelSize: 12
                    color: viewRoot.isRecording
                           ? Kromish.Theme.danger
                           : (viewRoot.dictation.connected && !viewRoot.isReady ? Kromish.Theme.attention : Kromish.Theme.textMuted)
                }
            }

            Rectangle {
                id: restartButton
                visible: viewRoot.dictation.connected
                Layout.alignment: Qt.AlignVCenter
                implicitWidth: Kromish.Theme.hit(32)
                implicitHeight: Kromish.Theme.hit(32)
                radius: height / 2
                color: restartMouse.containsMouse ? Kromish.Theme.controlHover : "transparent"

                Canvas {
                    anchors.centerIn: parent
                    width: 16
                    height: 16
                    readonly property color stroke: Kromish.Theme.textSecondary
                    onStrokeChanged: requestPaint()
                    onPaint: {
                        var ctx = getContext("2d")
                        ctx.reset()
                        ctx.strokeStyle = stroke
                        ctx.lineWidth = 1.5
                        ctx.lineCap = "round"
                        ctx.lineJoin = "round"
                        ctx.beginPath()
                        ctx.arc(8, 8, 5.2, -Math.PI * 0.2, Math.PI * 1.35)
                        ctx.stroke()
                        // arrowhead
                        ctx.beginPath()
                        ctx.moveTo(4.0, 2.2)
                        ctx.lineTo(5.6, 5.2)
                        ctx.lineTo(2.4, 5.2)
                        ctx.stroke()
                    }
                }

                MouseArea {
                    id: restartMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: viewRoot.dictation.restartDaemon()
                }
            }

            Rectangle {
                id: configureButton
                Layout.alignment: Qt.AlignVCenter
                implicitWidth: Kromish.Theme.hit(32)
                implicitHeight: Kromish.Theme.hit(32)
                radius: height / 2
                color: configureMouse.containsMouse ? Kromish.Theme.controlHover : "transparent"

                Canvas {
                    anchors.centerIn: parent
                    width: 16
                    height: 16
                    readonly property color stroke: Kromish.Theme.textSecondary
                    onStrokeChanged: requestPaint()
                    onPaint: {
                        var ctx = getContext("2d")
                        ctx.reset()
                        ctx.strokeStyle = stroke
                        ctx.lineWidth = 1.5
                        ctx.lineCap = "round"
                        ctx.lineJoin = "round"
                        var cx = 8, cy = 8
                        ctx.beginPath()
                        ctx.arc(cx, cy, 3.0, 0, Math.PI * 2)
                        ctx.stroke()
                        ctx.beginPath()
                        ctx.arc(cx, cy, 5.2, 0, Math.PI * 2)
                        ctx.stroke()
                        for (var i = 0; i < 6; i++) {
                            var a = i * Math.PI / 3
                            ctx.beginPath()
                            ctx.moveTo(cx + Math.cos(a) * 5.2, cy + Math.sin(a) * 5.2)
                            ctx.lineTo(cx + Math.cos(a) * 7.0, cy + Math.sin(a) * 7.0)
                            ctx.stroke()
                        }
                    }
                }

                MouseArea {
                    id: configureMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: viewRoot.configureRequested()
                }
            }
        }

        // The service is not there: one button brings it
        Card {
            visible: !viewRoot.dictation.connected

            RowLayout {
                Layout.fillWidth: true
                spacing: 10

                Text {
                    Layout.fillWidth: true
                    text: i18n("It listens to the microphone and types for you, on this computer only.")
                    textFormat: Text.PlainText
                    wrapMode: Text.WordWrap
                    font.pixelSize: 12
                    color: Kromish.Theme.textSecondary
                }

                FilledButton {
                    label: i18n("Start")
                    onPressed: viewRoot.dictation.startDaemon()
                }
            }
        }

        // The one action: start, or stop
        Rectangle {
            id: recordButton
            visible: viewRoot.dictation.connected
            Layout.fillWidth: true
            implicitHeight: Kromish.Theme.hit(44)
            radius: height / 2
            color: viewRoot.isRecording
                   ? Kromish.Theme.danger
                   : (!viewRoot.isReady
                      ? Kromish.Theme.control
                      : (recordMouse.containsMouse ? Kromish.Theme.primaryHover : Kromish.Theme.primary))

            Behavior on color { ColorAnimation { duration: 130 } }

            readonly property color ink: viewRoot.isRecording
                                         ? Kromish.Theme.textInverse
                                         : (!viewRoot.isReady ? Kromish.Theme.textDisabled : Kromish.Theme.primaryText)

            RowLayout {
                anchors.centerIn: parent
                spacing: 8

                MicGlyph {
                    recording: viewRoot.isRecording
                    ready: viewRoot.isReady || viewRoot.isRecording
                    color: recordButton.ink
                }

                Text {
                    text: viewRoot.isRecording
                          ? i18n("Stop dictation")
                          : (viewRoot.isStarting
                             ? i18n("Loading the engine…")
                             : (viewRoot.isTranscribing
                                ? i18n("Finishing…")
                                : (!viewRoot.hasCapture
                                   ? i18n("No microphone tool")
                                   : (!viewRoot.dictation.engineAvailable
                                      ? i18n("Engine not installed")
                                      : i18n("Start dictation")))))
                    textFormat: Text.PlainText
                    font.pixelSize: 14
                    font.weight: Font.Medium
                    color: recordButton.ink
                }
            }

            MouseArea {
                id: recordMouse
                anchors.fill: parent
                hoverEnabled: true
                enabled: viewRoot.canToggle
                cursorShape: viewRoot.canToggle ? Qt.PointingHandCursor : Qt.ArrowCursor
                onClicked: {
                    // The view closes, so the window that was written in has the keyboard again
                    viewRoot.closeRequested()
                    viewRoot.dictation.toggle()
                }
            }
        }

        // The voice, while it is listened to
        Rectangle {
            visible: viewRoot.isRecording
            Layout.fillWidth: true
            Layout.leftMargin: 16
            Layout.rightMargin: 16
            implicitHeight: 4
            radius: 2
            color: Kromish.Theme.control

            Rectangle {
                anchors.left: parent.left
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                width: Math.max(0, Math.min(parent.width, parent.width * viewRoot.dictation.micLevel))
                radius: 2
                color: Kromish.Theme.danger
                Behavior on width { NumberAnimation { duration: 70 } }
            }
        }

        // The language spoken
        RowLayout {
            visible: viewRoot.dictation.connected
            Layout.fillWidth: true
            spacing: 6

            Repeater {
                model: [
                    { code: "fr", label: "Français" },
                    { code: "en", label: "English" },
                    { code: "auto", label: i18n("Auto") }
                ]

                delegate: Chip {
                    required property var modelData
                    label: modelData.label
                    selected: viewRoot.dictation.language === modelData.code
                    onChosen: viewRoot.dictation.setLanguage(modelData.code)
                }
            }
        }

        // What was heard: the only place to read it when the text is not typed for the user,
        // and where the words still changing show (greyed) before they are final.
        Card {
            visible: heardText.text.length > 0 || changingText.text.length > 0
            spacing: 4

            Text {
                text: viewRoot.dictation.autoInject ? i18n("Heard") : i18n("Heard (not typed: select to copy)")
                textFormat: Text.PlainText
                font.pixelSize: 12
                font.weight: Font.Medium
                color: Kromish.Theme.textSecondary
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
                font.pixelSize: 13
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
                font.pixelSize: 13
                font.italic: true
                color: Kromish.Theme.textMuted
            }
        }

        // Something went wrong
        Card {
            visible: viewRoot.hasError

            Text {
                Layout.fillWidth: true
                text: viewRoot.dictation.errorMessage
                textFormat: Text.PlainText
                wrapMode: Text.WordWrap
                font.pixelSize: 12
                color: Kromish.Theme.danger
            }
        }

        // The graphics card is there but cannot be used before a restart
        Card {
            visible: viewRoot.dictation.connected && viewRoot.hasNvmlMismatch
            spacing: 2

            Text {
                Layout.fillWidth: true
                text: i18n("The graphics card needs a restart")
                textFormat: Text.PlainText
                font.pixelSize: 12
                font.weight: Font.Medium
                color: Kromish.Theme.attention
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

        // Settings: one switch, and two parts that stay folded
        Card {
            visible: viewRoot.dictation.connected
            padding: 6
            spacing: 2

            RowLayout {
                Layout.fillWidth: true
                Layout.leftMargin: 10
                Layout.rightMargin: 10
                Layout.topMargin: 6
                Layout.bottomMargin: 6
                spacing: 8

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 1

                    Text {
                        text: i18n("Type what I say")
                        textFormat: Text.PlainText
                        font.pixelSize: 13
                        color: Kromish.Theme.text
                    }

                    Text {
                        Layout.fillWidth: true
                        text: viewRoot.dictation.autoInject
                              ? i18n("Into the window that has the keyboard")
                              : i18n("Off: the text stays here, to read and copy")
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        font.pixelSize: 11
                        color: Kromish.Theme.textMuted
                    }
                }

                PillSwitch {
                    checked: viewRoot.dictation.autoInject
                    onToggled: viewRoot.dictation.setAutoInject(!viewRoot.dictation.autoInject)
                }
            }

            // A small model corrects each sentence before it is written (homophones, agreement)
            RowLayout {
                id: correctRow
                readonly property bool installed: viewRoot.dictation.correctorInstalled
                readonly property bool on: installed && viewRoot.dictation.correctSentences
                Layout.fillWidth: true
                Layout.leftMargin: 10
                Layout.rightMargin: 10
                Layout.topMargin: 6
                Layout.bottomMargin: 6
                spacing: 8

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 1

                    Text {
                        text: i18n("Correct mistakes")
                        textFormat: Text.PlainText
                        font.pixelSize: 13
                        color: Kromish.Theme.text
                    }

                    Text {
                        Layout.fillWidth: true
                        text: !correctRow.installed
                              ? (viewRoot.dictation.installing ? (viewRoot.dictation.installMessage || i18n("Downloading…"))
                                                                : i18n("Homophones and agreement, by a small model: %1 to download", "1.3 GB"))
                              : !correctRow.on ? i18n("Off: sentences are written as heard")
                              : viewRoot.dictation.correctorDevice.length > 0
                                ? i18n("Each sentence is checked, on %1", viewRoot.dictation.correctorDevice)
                                : i18n("Each sentence is checked before it is written")
                        textFormat: Text.PlainText
                        wrapMode: Text.WordWrap
                        font.pixelSize: 11
                        color: Kromish.Theme.textMuted
                    }
                }

                PillSwitch {
                    checked: correctRow.on
                    enabled: !viewRoot.dictation.installing
                    onToggled: {
                        if (!correctRow.installed) {
                            // The switch says so in its line: turning it on downloads the model
                            viewRoot.dictation.setCorrectSentences(true)
                            viewRoot.dictation.installCorrector()
                        } else {
                            viewRoot.dictation.setCorrectSentences(!viewRoot.dictation.correctSentences)
                        }
                    }
                }
            }

            FoldRow {
                title: i18n("Engine")
                detail: viewRoot.dictation.engineAvailable
                        ? viewRoot.dictation.engineName
                        : (viewRoot.dictation.engineName ? i18n("%1 · not installed", viewRoot.dictation.engineName) : i18n("None"))
                detailColor: viewRoot.dictation.engineAvailable ? Kromish.Theme.textMuted : Kromish.Theme.attention
                open: viewRoot.shownPart === "engine"
                onToggled: viewRoot.openPart = open ? "closed" : "engine"
            }

            ColumnLayout {
                visible: viewRoot.shownPart === "engine"
                Layout.fillWidth: true
                Layout.leftMargin: 10
                Layout.rightMargin: 10
                Layout.bottomMargin: 8
                spacing: 8

                Text {
                    visible: !viewRoot.dictation.engineAvailable && viewRoot.dictation.engineHint.length > 0 && !viewRoot.dictation.installing
                    Layout.fillWidth: true
                    text: viewRoot.dictation.engineHint
                    textFormat: Text.PlainText
                    wrapMode: Text.WordWrap
                    font.pixelSize: 11
                    color: Kromish.Theme.textMuted
                }

                FilledButton {
                    visible: !viewRoot.dictation.engineAvailable && viewRoot.dictation.engineCanInstall && !viewRoot.dictation.installing
                    Layout.fillWidth: true
                    label: viewRoot.dictation.engineInstallSize.length > 0
                           ? i18n("Download & install (%1)", viewRoot.dictation.engineInstallSize)
                           : i18n("Download & install")
                    onPressed: viewRoot.dictation.installEngine(viewRoot.dictation.engineId)
                }

                // A download in progress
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
                            text: viewRoot.dictation.installProgress + " %"
                            textFormat: Text.PlainText
                            font.pixelSize: 11
                            font.weight: Font.Medium
                            color: Kromish.Theme.primary
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 4
                        radius: 2
                        color: Kromish.Theme.control

                        Rectangle {
                            anchors.left: parent.left
                            anchors.top: parent.top
                            anchors.bottom: parent.bottom
                            width: Math.max(0, Math.min(parent.width, parent.width * (viewRoot.dictation.installProgress / 100.0)))
                            radius: 2
                            color: Kromish.Theme.primary
                            Behavior on width { NumberAnimation { duration: 120 } }
                        }
                    }
                }

                // Engines are sorted by the graphics memory they need; "Auto" follows the machine
                Text {
                    text: i18n("Graphics memory to use")
                    textFormat: Text.PlainText
                    font.pixelSize: 12
                    font.weight: Font.Medium
                    color: Kromish.Theme.textSecondary
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 4

                    Repeater {
                        model: [
                            { mode: "auto", label: i18n("Auto") },
                            { mode: "0", label: i18n("None") },
                            { mode: "1", label: i18n("%1 GB", 2) },
                            { mode: "2", label: i18n("%1 GB", 6) },
                            { mode: "3", label: i18n("%1 GB", 12) }
                        ]

                        delegate: Chip {
                            required property var modelData
                            implicitHeight: Kromish.Theme.hit(28)
                            label: modelData.label
                            selected: viewRoot.dictation.tierMode === modelData.mode
                            onChosen: viewRoot.dictation.setTierMode(modelData.mode)
                        }
                    }
                }

                // The engines of that size: the dot is green when one is installed
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2

                    Repeater {
                        model: (viewRoot.dictation.engines || []).filter(function(engine) {
                            return engine.tier === viewRoot.dictation.effectiveTier
                        })

                        delegate: Rectangle {
                            id: engineRow
                            required property var modelData
                            readonly property bool selected: viewRoot.dictation.engineId === modelData.id
                            Layout.fillWidth: true
                            implicitHeight: Kromish.Theme.hit(32)
                            radius: 10
                            color: selected
                                   ? Kromish.Theme.selection
                                   : (engineRowMouse.containsMouse ? Kromish.Theme.hover : "transparent")

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 10
                                anchors.rightMargin: 10
                                spacing: 8

                                Rectangle {
                                    Layout.preferredWidth: 8
                                    Layout.preferredHeight: 8
                                    radius: 4
                                    color: engineRow.modelData.available ? Kromish.Theme.success : Kromish.Theme.inactive
                                }

                                Text {
                                    Layout.fillWidth: true
                                    text: engineRow.modelData.name
                                    textFormat: Text.PlainText
                                    elide: Text.ElideRight
                                    font.pixelSize: 12
                                    font.weight: engineRow.selected ? Font.Medium : Font.Normal
                                    color: Kromish.Theme.text
                                }

                                Text {
                                    visible: !engineRow.modelData.available && Boolean(engineRow.modelData.install_size_hint)
                                    text: engineRow.modelData.install_size_hint || ""
                                    textFormat: Text.PlainText
                                    font.pixelSize: 11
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

                // For whoever looks for the cause of a problem
                Text {
                    Layout.fillWidth: true
                    text: i18n("Microphone: %1 · Typing: %2", viewRoot.dictation.captureBackend || i18n("None"),
                               viewRoot.dictation.injectionBackend || i18n("None"))
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    font.pixelSize: 11
                    color: Kromish.Theme.textMuted
                }
            }

            FoldRow {
                title: i18n("Vocabulary")
                detail: i18np("%1 word", "%1 words", viewRoot.dictation.glossaryTerms.length)
                open: viewRoot.shownPart === "vocabulary"
                onToggled: viewRoot.openPart = open ? "closed" : "vocabulary"
            }

            ColumnLayout {
                visible: viewRoot.shownPart === "vocabulary"
                Layout.fillWidth: true
                Layout.leftMargin: 10
                Layout.rightMargin: 10
                Layout.bottomMargin: 8
                spacing: 8

                Text {
                    Layout.fillWidth: true
                    text: i18n("Names and technical words the engine should recognise.")
                    textFormat: Text.PlainText
                    wrapMode: Text.WordWrap
                    font.pixelSize: 11
                    color: Kromish.Theme.textMuted
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: Kromish.Theme.hit(32)
                        radius: height / 2
                        color: Kromish.Theme.field
                        border.width: newTermInput.activeFocus ? 2 : 0
                        border.color: Kromish.Theme.primary

                        TextInput {
                            id: newTermInput
                            anchors.fill: parent
                            anchors.leftMargin: 14
                            anchors.rightMargin: 14
                            verticalAlignment: TextInput.AlignVCenter
                            font.pixelSize: 12
                            color: Kromish.Theme.text
                            selectionColor: Kromish.Theme.accent
                            selectedTextColor: Kromish.Theme.accentText
                            clip: true
                            onAccepted: viewRoot.addTerm()

                            Text {
                                anchors.fill: parent
                                verticalAlignment: Text.AlignVCenter
                                visible: !newTermInput.text && !newTermInput.activeFocus
                                text: i18n("Add a word…")
                                textFormat: Text.PlainText
                                font.pixelSize: 12
                                color: Kromish.Theme.textMuted
                            }
                        }
                    }

                    FilledButton {
                        label: i18n("Add")
                        onPressed: viewRoot.addTerm()
                    }
                }

                Chip {
                    Layout.fillWidth: false
                    Layout.preferredWidth: implicitWidth
                    implicitHeight: Kromish.Theme.hit(28)
                    label: i18n("Edit the whole list…")
                    onChosen: viewRoot.dictation.openGlossaryFile()
                }
            }
        }
    }
}
