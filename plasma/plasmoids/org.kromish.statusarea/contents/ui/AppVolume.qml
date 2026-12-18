import QtQuick
import QtQuick.Layouts

import org.kde.kirigami as Kirigami

import org.kromish.tray as Kromish

// Volume of one application playing sound
ColumnLayout {
    id: app

    required property var model
    readonly property var stream: model.PulseObject
    readonly property string name: model.Client && model.Client.name ? model.Client.name : (model.Name || i18n("Application"))

    visible: !model.VirtualStream
    Layout.fillWidth: true
    spacing: 4

    RowLayout {
        Layout.fillWidth: true
        spacing: 8

        Kirigami.Icon {
            Layout.preferredWidth: 16
            Layout.preferredHeight: 16
            source: app.model.IconName || "audio-x-generic"
        }

        Text {
            Layout.fillWidth: true
            textFormat: Text.PlainText
            text: app.name
            font.pixelSize: 12
            color: Kromish.Theme.text
            elide: Text.ElideRight
        }
    }

    MaterialSlider {
        Layout.fillWidth: true
        value: app.stream ? Math.min(1, app.stream.volume / 65536) : 0
        muted: app.stream ? app.stream.muted : false
        iconName: muted ? "volume-mute" : "volume"
        accentColor: Kromish.Theme.accent
        accentIconColor: Kromish.Theme.accentText
        onIconClicked: if (app.stream) app.stream.muted = !app.stream.muted
        onMoved: function(ratio) {
            if (!app.stream) return
            app.stream.muted = false
            app.stream.volume = Math.round(ratio * 65536)
        }
    }
}
