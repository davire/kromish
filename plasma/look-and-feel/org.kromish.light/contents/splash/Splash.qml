/*
    SPDX-FileCopyrightText: 2026 David Virebayre
    SPDX-License-Identifier: GPL-3.0-or-later
*/

// Splash screen while the session starts, shared by Kromish Light and Kromish Dark.
// Its colours come from the colour scheme, so it follows the light or dark theme in use.
import QtQuick
import org.kde.kirigami as Kirigami

Rectangle {
    id: root
    // Kirigami's colours stay at their default here: Qt's palette carries the colour scheme
    SystemPalette { id: palette }
    color: palette.window

    // Set by ksplash, from 1 to 6, as the session starts
    property int stage

    Column {
        anchors.centerIn: parent
        spacing: Kirigami.Units.gridUnit * 2
        opacity: root.stage >= 2 ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Kirigami.Units.veryLongDuration; easing.type: Easing.InOutQuad } }

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: "Kromish"
            color: palette.windowText
            font.pixelSize: Kirigami.Units.gridUnit * 3
            font.weight: Font.Light
            textFormat: Text.PlainText
        }

        // Progress through the stages, in the accent colour
        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            width: Kirigami.Units.gridUnit * 12
            height: 4
            radius: 2
            color: Qt.alpha(palette.windowText, 0.12)
            Rectangle {
                height: parent.height
                radius: parent.radius
                color: palette.highlight
                width: parent.width * Math.min(root.stage, 6) / 6
                Behavior on width { NumberAnimation { duration: Kirigami.Units.longDuration; easing.type: Easing.OutCubic } }
            }
        }
    }
}
