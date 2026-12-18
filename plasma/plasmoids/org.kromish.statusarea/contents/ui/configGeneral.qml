import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

// Settings of the status area. Its shortcuts are in System Settings → Shortcuts → Kromish Status Area.
Kirigami.FormLayout {
    property alias cfg_showTotePill: toteCheck.checked
    property alias cfg_showInputPill: inputCheck.checked
    property alias cfg_showMediaPill: mediaCheck.checked
    property alias cfg_showClipboardPill: clipboardCheck.checked
    property alias cfg_showPhonePill: phoneCheck.checked
    property alias cfg_showBatteryPercent: batteryCheck.checked
    property alias cfg_volumeStep: stepSpin.value

    QQC2.CheckBox {
        id: toteCheck
        Kirigami.FormData.label: i18n("Pills on the shelf:")
        text: i18n("Pinned and recent files")
    }
    QQC2.CheckBox {
        id: inputCheck
        text: i18n("Keyboard layouts and characters")
    }
    QQC2.CheckBox {
        id: mediaCheck
        text: i18n("Media, while something plays")
    }
    QQC2.CheckBox {
        id: clipboardCheck
        text: i18n("Clipboard")
    }
    QQC2.CheckBox {
        id: phoneCheck
        text: i18n("Phone")
    }

    Item { Kirigami.FormData.isSection: true }

    QQC2.CheckBox {
        id: batteryCheck
        Kirigami.FormData.label: i18n("Battery:")
        text: i18n("Show the percentage next to the clock")
    }

    QQC2.SpinBox {
        id: stepSpin
        Kirigami.FormData.label: i18n("Volume step of the wheel:")
        from: 1
        to: 20
        textFromValue: function(value) { return i18n("%1 %", value) }
        valueFromText: function(text) { return parseInt(text) }
    }
}
