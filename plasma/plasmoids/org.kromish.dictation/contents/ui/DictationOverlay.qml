pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Window

import org.kde.layershell 1.0 as LayerShell
import org.kde.taskmanager as TaskManager

import org.kromish.tray as Kromish

// Centered, click-through overlay shown while dictating so the user does not have to watch
// the shelf icon to know when to speak: pastel blue with rotating arcs while getting ready,
// pastel green while listening, and pastel red briefly when there is an issue.
Item {
    id: overlay

    required property Kromish.DictationClient dictation
    property bool overlayEnabled: true
    property bool allMonitors: false
    property bool isDark: false

    // Temporary red error flash triggered when dictation cannot start (e.g. shortcut pressed
    // while offline or before an engine is installed).
    property bool errorFlash: false

    readonly property string daemonState: dictation.daemonState
    readonly property bool isStarting: daemonState === "starting"
    readonly property bool isRecording: daemonState === "recording"
    readonly property bool isTranscribing: daemonState === "transcribing"
    readonly property bool isError: errorFlash || daemonState === "error"

    readonly property string phase: {
        if (isRecording) return "ready"
        if (isStarting || isTranscribing) return "loading"
        if (isError) return "error"
        return "hidden"
    }

    readonly property bool shouldShow: overlayEnabled && phase !== "hidden"

    // Retain the last visible phase during the fade-out so the badge does not change color
    // on its way out.
    property string displayPhase: "loading"
    onPhaseChanged: {
        if (phase !== "hidden") displayPhase = phase
    }

    // Pastel palette tuned for quick peripheral recognition over both light and dark apps.
    readonly property color badgeFill: {
        if (displayPhase === "ready") return "#C9F2D4"
        if (displayPhase === "error") return "#FAD0D0"
        return "#CFE2FF"
    }
    readonly property color badgeRing: {
        if (displayPhase === "ready") return "#2E8B57"
        if (displayPhase === "error") return "#C63D3D"
        return "#2E66B8"
    }
    readonly property color glyphColor: {
        if (displayPhase === "ready") return "#134729"
        if (displayPhase === "error") return "#6E1818"
        return "#153766"
    }

    function flashError() {
        if (!overlayEnabled) return
        errorFlash = true
        errorTimer.restart()
    }

    Timer {
        id: errorTimer
        interval: 2200
        repeat: false
        onTriggered: overlay.errorFlash = false
    }

    // Automatically hide a daemon "error" state after a short glance so the overlay does not
    // sit in the middle of the screen indefinitely.
    property bool daemonErrorExpired: false
    onDaemonStateChanged: {
        if (daemonState === "error") {
            daemonErrorExpired = false
            daemonErrorTimer.restart()
        } else {
            daemonErrorTimer.stop()
            daemonErrorExpired = false
        }
    }
    Timer {
        id: daemonErrorTimer
        interval: 2600
        repeat: false
        onTriggered: overlay.daemonErrorExpired = true
    }

    readonly property bool effectiveShow: overlayEnabled && (
        isRecording || isStarting || isTranscribing || errorFlash || (daemonState === "error" && !daemonErrorExpired)
    )

    // Delay hiding the native Wayland surface until the fade-out finishes.
    property bool windowVisible: false
    onEffectiveShowChanged: {
        if (effectiveShow) {
            hideTimer.stop()
            windowVisible = true
        } else {
            hideTimer.restart()
        }
    }
    Timer {
        id: hideTimer
        interval: 160
        repeat: false
        onTriggered: if (!overlay.effectiveShow) overlay.windowVisible = false
    }

    // Track the focused window's monitor when allMonitors is false.
    TaskManager.TasksModel {
        id: tasksModel
        groupMode: TaskManager.TasksModel.GroupDisabled
    }

    readonly property var targetScreens: {
        var screens = Application.screens
        if (!screens || screens.length === 0) return []
        if (allMonitors || screens.length === 1) return screens

        var active = tasksModel.activeTask
        if (active) {
            var rect = tasksModel.data(active, TaskManager.AbstractTasksModel.ScreenGeometry)
            if (rect && rect.width > 0 && rect.height > 0) {
                var cx = rect.x + rect.width / 2
                var cy = rect.y + rect.height / 2
                for (var i = 0; i < screens.length; i++) {
                    var s = screens[i]
                    if (cx >= s.virtualX && cx < s.virtualX + s.width &&
                        cy >= s.virtualY && cy < s.virtualY + s.height) {
                        return [s]
                    }
                }
            }
        }
        // Fallback: no active window (e.g. desktop or layer-shell focus) -> show on all monitors.
        return screens
    }

    readonly property real levelScale: isRecording
        ? 1.0 + Math.min(1.0, Math.max(0.0, dictation.micLevel * 2.4)) * 0.22
        : 1.0

    visible: false

    Instantiator {
        active: overlay.overlayEnabled
        model: overlay.targetScreens

        delegate: Window {
            id: win
            required property var modelData

            screen: modelData
            width: 176
            height: 176
            color: "transparent"
            visible: overlay.windowVisible
            flags: Qt.FramelessWindowHint | Qt.WindowDoesNotAcceptFocus | Qt.WindowTransparentForInput

            // No anchors -> centered on the target output.
            LayerShell.Window.anchors: LayerShell.Window.AnchorNone
            LayerShell.Window.layer: LayerShell.Window.LayerOverlay
            LayerShell.Window.exclusionZone: -1
            LayerShell.Window.keyboardInteractivity: LayerShell.Window.KeyboardInteractivityNone

            Item {
                anchors.fill: parent
                opacity: overlay.effectiveShow ? 1.0 : 0.0
                Behavior on opacity { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }

                // Soft outer pulse reacting to live microphone level while listening.
                Rectangle {
                    anchors.centerIn: parent
                    width: 132 * overlay.levelScale
                    height: width
                    radius: width / 2
                    visible: overlay.displayPhase === "ready"
                    color: Qt.rgba(overlay.badgeRing.r, overlay.badgeRing.g, overlay.badgeRing.b, 0.20)
                    Behavior on width { NumberAnimation { duration: 80; easing.type: Easing.OutQuad } }
                }

                // Main pastel circle.
                Rectangle {
                    id: badge
                    anchors.centerIn: parent
                    width: 120
                    height: 120
                    radius: 60
                    color: Qt.rgba(overlay.badgeFill.r, overlay.badgeFill.g, overlay.badgeFill.b, 0.94)
                    border.width: 2
                    border.color: Qt.rgba(overlay.badgeRing.r, overlay.badgeRing.g, overlay.badgeRing.b, 0.55)

                    Behavior on color { ColorAnimation { duration: 160 } }
                    Behavior on border.color { ColorAnimation { duration: 160 } }

                    // Subtle inner shadow ring for readability on very bright backgrounds.
                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: -3
                        radius: width / 2
                        color: "transparent"
                        border.width: 1
                        border.color: Qt.rgba(0, 0, 0, overlay.isDark ? 0.30 : 0.10)
                    }

                    MicGlyph {
                        anchors.centerIn: parent
                        width: 56
                        height: 56
                        recording: false
                        ready: overlay.displayPhase !== "error"
                        color: overlay.glyphColor
                        Behavior on color { ColorAnimation { duration: 160 } }
                    }
                }

                // Rotating arcs while getting ready / finishing.
                Canvas {
                    id: spinner
                    anchors.centerIn: parent
                    width: 144
                    height: 144
                    visible: overlay.displayPhase === "loading" && overlay.windowVisible
                    readonly property color strokeColor: overlay.badgeRing
                    onStrokeColorChanged: requestPaint()
                    onVisibleChanged: if (visible) requestPaint()
                    onPaint: {
                        var ctx = getContext("2d")
                        ctx.reset()
                        ctx.strokeStyle = strokeColor
                        ctx.lineWidth = 4
                        ctx.lineCap = "round"
                        var cx = width / 2
                        var cy = height / 2
                        var r = width / 2 - 4

                        // Two opposing arcs for a balanced loading indicator.
                        ctx.beginPath()
                        ctx.arc(cx, cy, r, -0.35 * Math.PI, 0.20 * Math.PI, false)
                        ctx.stroke()

                        ctx.beginPath()
                        ctx.arc(cx, cy, r, 0.65 * Math.PI, 1.20 * Math.PI, false)
                        ctx.stroke()
                    }
                    RotationAnimator on rotation {
                        running: spinner.visible
                        from: 0
                        to: 360
                        duration: 1050
                        loops: Animation.Infinite
                    }
                }
            }
        }
    }
}
