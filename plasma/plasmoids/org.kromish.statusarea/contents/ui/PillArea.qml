import QtQuick

import org.kde.plasma.core as PlasmaCore

// Mouse area of a pill, with a tooltip of its own: Plasma centres it on the pill. The tooltip of
// the whole widget would be centred on the status area, far from the pill it describes.
PlasmaCore.ToolTipArea {
    id: pillArea

    property alias acceptedButtons: mouseArea.acceptedButtons
    signal clicked(var mouse)
    signal scrolled(int steps) // wheel notches, positive upwards
    signal held() // a finger held still, where a pointer would click with its right button
    signal swipedUp() // a finger, or the pointer with its button held, moved up from the shelf

    anchors.fill: parent
    location: PlasmaCore.Types.BottomEdge
    textFormat: Text.PlainText

    // A child, not a sibling: above the tooltip area, it would hide the hovering from it
    MouseArea {
        id: mouseArea
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor

        property real pressY: 0
        property bool done: false // a hold or a swipe: the release clicks nothing
        onPressed: function(mouse) {
            pressY = mouse.y
            done = false
        }
        onPositionChanged: function(mouse) {
            if (!pressed || done || pressY - mouse.y < 24) return
            done = true
            pillArea.swipedUp()
        }
        onPressAndHold: function(mouse) {
            if (done || mouse.source === Qt.MouseEventNotSynthesized) {
                mouse.accepted = false // a slow click stays a click
                return
            }
            done = true
            pillArea.held()
        }
        onClicked: function(mouse) {
            if (!done) pillArea.clicked(mouse)
        }

        // Touchpads send fractions of a notch
        property int pending: 0
        onWheel: function(wheel) {
            pending += wheel.angleDelta.y
            var steps = Math.trunc(pending / 120)
            pending -= steps * 120
            if (steps !== 0) pillArea.scrolled(steps)
        }
    }
}
