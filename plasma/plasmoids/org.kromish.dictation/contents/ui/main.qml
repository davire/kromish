pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts

import org.kde.kirigami as Kirigami
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.plasmoid

import org.kromish.tray as Kromish

PlasmoidItem {
    id: root

    preferredRepresentation: compactRepresentation

    readonly property bool isDark: Kirigami.Theme.backgroundColor.hslLightness < 0.5
    readonly property bool showLanguageBadge: Boolean(Plasmoid.configuration.showLanguageBadge)
    readonly property bool autoStartDaemon: Boolean(Plasmoid.configuration.autoStartDaemon)
    readonly property bool showOverlay: Plasmoid.configuration.showOverlay !== false
    readonly property bool overlayAllMonitors: Boolean(Plasmoid.configuration.overlayAllMonitors)
    readonly property bool isStarting: dictation.daemonState === "starting"
    readonly property bool isRecording: dictation.daemonState === "recording"
    readonly property bool isTranscribing: dictation.daemonState === "transcribing"
    readonly property bool hasCapture: dictation.captureBackend !== "" && dictation.captureBackend !== "none"
    readonly property bool isReady: dictation.connected && dictation.engineAvailable && root.hasCapture

    // A dictation may follow: the corrector gets ready meanwhile (it takes a few seconds)
    onExpandedChanged: if (root.expanded && dictation.connected) dictation.prepare()

    Binding { target: Kromish.Theme; property: "isDark"; value: root.isDark }
    Binding { target: Kromish.Theme; property: "accentSoft"; value: trayModel.accentColor }
    Binding { target: Kromish.Theme; property: "accentInk"; value: trayModel.accentTextColor }
    Binding { target: Kromish.Theme; property: "accentStrong"; value: trayModel.accentPrimaryColor }

    Kromish.TrayModel {
        id: trayModel
        Component.onCompleted: enableDictationShortcut()
        onDictationShortcutTriggered: root.toggleDictation()
    }

    // What the microphone pill and the shortcut (Alt+Shift+D, and Meta+D where it is free) do: start or stop,
    // or show what is missing when a dictation cannot start.
    function toggleDictation() {
        if (!root.isReady && !root.isRecording) {
            overlay.flashError()
            root.expanded = !root.expanded
        } else {
            if (root.expanded) root.expanded = false
            dictation.toggle()
        }
    }

    DictationOverlay {
        id: overlay
        dictation: dictation
        overlayEnabled: root.showOverlay
        allMonitors: root.overlayAllMonitors
        isDark: root.isDark
    }

    Kromish.DictationClient {
        id: dictation
        Component.onCompleted: {
            if (root.autoStartDaemon && !connected) {
                startDaemon()
            }
        }
    }

    readonly property string languageLabel: {
        if (dictation.language === "en") return "EN"
        if (dictation.language === "auto") return "FR/EN"
        return "FR"
    }

    readonly property string statusSummary: {
        if (!dictation.connected) return i18n("Daemon offline")
        if (root.isStarting) return i18n("Loading the engine… Speak when the microphone turns red.")
        if (root.isRecording) return i18n("Listening…")
        if (root.isTranscribing) return i18n("Finishing…")
        if (!root.hasCapture) return i18n("No microphone tool")
        if (!dictation.engineAvailable) return i18n("Engine not installed · %1", dictation.engineName || i18n("No engine"))
        if (dictation.daemonState === "error") return i18n("Error")
        return i18n("Tier %1 · %2", dictation.effectiveTier, dictation.engineName || i18n("No engine"))
    }

    toolTipMainText: i18n("Dictation (%1)", root.languageLabel)
    toolTipSubText: root.statusSummary

    compactRepresentation: Item {
        id: compactRoot
        implicitWidth: pillRect.implicitWidth
        implicitHeight: 36
        Layout.fillWidth: false
        Layout.minimumWidth: implicitWidth
        Layout.preferredWidth: implicitWidth
        Layout.maximumWidth: implicitWidth
        Layout.minimumHeight: 36

        Kromish.PanelClickWatcher {
            target: compactRoot
            active: root.expanded
            onClickedOutside: root.expanded = false
        }

        Rectangle {
            id: pillRect
            anchors.verticalCenter: parent.verticalCenter
            implicitWidth: 32
            width: 32
            height: 32
            radius: 16
            color: root.isRecording
                   ? Kromish.Theme.danger
                   : (root.isStarting
                      ? Kromish.Theme.primary
                      : (root.expanded
                         ? Kromish.Theme.accent
                         : (pillMouse.containsMouse ? Kromish.Theme.pillHover : Kromish.Theme.pill)))

            Behavior on color { ColorAnimation { duration: 130 } }

            MicGlyph {
                anchors.centerIn: parent
                recording: root.isRecording
                ready: root.isReady
                color: root.isRecording
                       ? Kromish.Theme.textInverse
                       : (root.isStarting
                          ? Kromish.Theme.primaryText
                          : (root.expanded
                             ? Kromish.Theme.accentText
                             : (root.isReady ? Kromish.Theme.text : Kromish.Theme.textMuted)))
            }

            // The engine is loading (the first dictation, or one after a long pause): an arc turns
            // around the microphone until it listens. Nothing is heard yet, and the colour alone
            // would not say "wait".
            Canvas {
                id: loadingRing
                anchors.fill: parent
                visible: root.isStarting
                readonly property color strokeColor: Kromish.Theme.primaryText
                onStrokeColorChanged: requestPaint()
                onPaint: {
                    var ctx = getContext("2d")
                    ctx.reset()
                    ctx.strokeStyle = strokeColor
                    ctx.lineWidth = 2
                    ctx.lineCap = "round"
                    ctx.beginPath()
                    ctx.arc(width / 2, height / 2, width / 2 - 3, 0, 0.6 * Math.PI, false)
                    ctx.stroke()
                }
                RotationAnimator on rotation {
                    running: loadingRing.visible
                    from: 0
                    to: 360
                    duration: 900
                    loops: Animation.Infinite
                }
            }

            // Left-click: toggle dictation (or open popup if setup is incomplete).
            // Right-click: open/close configuration & language popup.
            MouseArea {
                id: pillMouse
                anchors.fill: parent
                hoverEnabled: true
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                cursorShape: Qt.PointingHandCursor
                onClicked: function(mouse) {
                    if (mouse.button === Qt.RightButton) {
                        root.expanded = !root.expanded
                    } else {
                        root.toggleDictation()
                    }
                }
            }
        }
    }

    fullRepresentation: Item {
        id: popupRoot
        implicitWidth: 376 // as the views of the status area
        implicitHeight: dictationView.desiredHeight
        Layout.minimumWidth: 360
        Layout.preferredWidth: 376
        Layout.minimumHeight: implicitHeight
        Layout.maximumHeight: implicitHeight
        Layout.preferredHeight: implicitHeight

        DictationView {
            id: dictationView
            anchors.fill: parent
            anchors.margins: 14
            dictation: dictation
            shown: root.expanded
            onCloseRequested: root.expanded = false
            onConfigureRequested: {
                root.expanded = false
                var action = Plasmoid.internalAction("configure")
                if (action) action.trigger()
            }
        }
    }
}
