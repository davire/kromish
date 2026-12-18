import QtQuick

import org.kde.kirigami as Kirigami

// Swipes the item it is in sideways, to remove what it shows: a finger, the pointer with its button
// held, or two fingers on a touchpad (forwarded by the list with scrollBy). The item follows and fades;
// past a third of its width, or flicked, it goes away and `dismissed` is emitted, else it comes back.
// The item takes `transform: swipe.shift` and `opacity: swipe.fade`.
// Clicks of the item must come from handlers (TapHandler), which share the press with this one:
// a MouseArea over the item would take the press for itself.
DragHandler {
    id: swipe

    signal dismissed()

    readonly property Translate shift: Translate {}
    readonly property real fade: 1 - 0.8 * Math.min(1, Math.abs(shift.x) / Math.max(1, parent ? parent.width : 1))

    target: null
    yAxis.enabled: false

    onActiveTranslationChanged: if (active) shift.x = activeTranslation.x
    onActiveChanged: {
        if (active) back.stop()
        else settle(centroid.velocity.x)
    }

    function settle(velocity) {
        var width = parent ? parent.width : 1
        var flicked = Math.abs(velocity) > 900 && velocity * shift.x > 0
        if (flicked || Math.abs(shift.x) > width * 0.35) {
            away.to = (shift.x < 0 ? -1.2 : 1.2) * width
            away.start()
        } else {
            back.start()
        }
    }

    // Two fingers on a touchpad: the item follows them, and settles once they stop
    function scrollBy(event) {
        if (away.running) return
        var delta = event.pixelDelta.x !== 0 ? event.pixelDelta.x : event.angleDelta.x / 4
        // Without natural scrolling, fingers moving right scroll to the right: a negative delta
        back.stop()
        shift.x += event.inverted ? delta : -delta
        touchpadStop.restart()
    }

    property Timer touchpadStop: Timer {
        interval: 200
        onTriggered: swipe.settle(0)
    }
    property NumberAnimation away: NumberAnimation {
        target: swipe.shift
        property: "x"
        duration: Kirigami.Units.shortDuration
        easing.type: Easing.InCubic
        onFinished: swipe.dismissed()
    }
    property NumberAnimation back: NumberAnimation {
        target: swipe.shift
        property: "x"
        to: 0
        duration: Kirigami.Units.longDuration
        easing.type: Easing.OutCubic
    }
}
