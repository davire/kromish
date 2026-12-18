import QtQuick
import QtQuick.Layouts

import org.kromish.tray as Kromish

// Screens dimmed by the system, as when the power management dims an idle screen, with the way out.
// Shows nothing while no screen is dimmed.
RowLayout {
    id: notice

    required property var dimming // ScreenDimming
    // The screens it is about; all of them by default
    property var outputs: dimming.outputs
    readonly property var dimmed: outputs.filter(output => output.dimming < 100)
    signal restore()

    visible: dimmed.length > 0
    Layout.fillWidth: true
    spacing: 8

    Text {
        Layout.fillWidth: true
        textFormat: Text.PlainText
        wrapMode: Text.WordWrap
        font.pixelSize: 11
        color: Kromish.Theme.textSecondary
        text: notice.dimmed.length === 1
            ? i18n("Dimmed to %1% by the system", notice.dimmed[0].dimming)
            : i18np("%1 screen dimmed by the system", "%1 screens dimmed by the system", notice.dimmed.length)
    }

    PillButton {
        Layout.preferredHeight: 28
        fontSize: 11
        text: i18n("Restore")
        onClicked: notice.restore()
    }
}
