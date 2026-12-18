import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts

ColumnLayout {
    property alias cfg_showLanguageBadge: showLangCheck.checked
    property alias cfg_autoStartDaemon: autoStartCheck.checked

    QQC2.CheckBox {
        id: showLangCheck
        text: i18n("Show the active language badge (FR / EN) on the shelf")
    }

    QQC2.CheckBox {
        id: autoStartCheck
        text: i18n("Start the dictation daemon automatically when the widget loads")
    }
}
