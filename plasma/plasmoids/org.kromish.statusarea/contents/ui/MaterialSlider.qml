pragma ComponentBehavior: Bound

import QtQuick

import org.kromish.tray as Kromish

Item {
    id: slider
    property real value: 0.5
    property string iconName: "volume"
    property bool muted: false
    property color accentColor: Kromish.Theme.accent
    property color accentIconColor: Kromish.Theme.accentText
    // Follows the pointer while dragging, then the real value again: assigning value would break its binding
    property real dragged: 0
    readonly property real shownValue: mouseArea.pressed && mouseArea.adjusting ? dragged : value
    signal grabbed() // before the first move of a drag
    signal moved(real newValue)
    signal iconClicked()

    implicitHeight: 36
    height: 36

    Rectangle {
        id: track
        anchors.fill: parent
        radius: 18
        color: Kromish.Theme.pill

        Rectangle {
            id: fillPill
            height: parent.height
            width: Math.max(36, Math.min(parent.width, parent.width * slider.shownValue))
            radius: 18
            color: slider.muted ? Kromish.Theme.inactive : slider.accentColor

            Behavior on color { ColorAnimation { duration: 120 } }
        }

        ChromeIcons {
            id: sliderIcon
            anchors.left: parent.left
            anchors.leftMargin: 10
            anchors.verticalCenter: parent.verticalCenter
            name: slider.iconName
            size: 18
            color: slider.muted ? Kromish.Theme.textSecondary : slider.accentIconColor
        }
    }

    MouseArea {
        id: mouseArea
        property bool adjusting: false
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        function updateFromX(mx) {
            var ratio = Math.max(0.0, Math.min(1.0, mx / width))
            slider.dragged = ratio
            slider.moved(ratio)
        }
        onPressed: function(mouse) {
            adjusting = mouse.x > 36
            if (!adjusting) {
                slider.iconClicked()
            } else {
                slider.grabbed()
                updateFromX(mouse.x)
            }
        }
        onPositionChanged: function(mouse) {
            if (pressed && adjusting) {
                updateFromX(mouse.x)
            }
        }
    }
}
