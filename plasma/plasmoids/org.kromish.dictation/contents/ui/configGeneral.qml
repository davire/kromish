import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts

import org.kromish.tray as Kromish

ColumnLayout {
    property alias cfg_showLanguageBadge: showLangCheck.checked
    property alias cfg_autoStartDaemon: autoStartCheck.checked
    property alias cfg_showOverlay: showOverlayCheck.checked
    property alias cfg_overlayAllMonitors: overlayAllMonitorsCheck.checked

    QQC2.CheckBox {
        id: showLangCheck
        text: i18n("Show the active language badge (FR / EN) on the shelf")
    }

    QQC2.CheckBox {
        id: autoStartCheck
        text: i18n("Start the dictation daemon automatically when the widget loads")
    }

    QQC2.CheckBox {
        id: showOverlayCheck
        text: i18n("Show a centered microphone overlay while dictating")
    }

    QQC2.CheckBox {
        id: overlayAllMonitorsCheck
        Layout.leftMargin: 24
        enabled: showOverlayCheck.checked
        text: i18n("Show the overlay on all monitors")
    }

    // Meta+D is the key of the dictation on ChromeOS, and of "Peek at Desktop" on KDE: Kromish
    // does not take it, it says who holds it and moves it when asked.
    Kromish.DictationShortcut {
        id: shortcut
    }

    QQC2.Label {
        Layout.topMargin: 12
        Layout.fillWidth: true
        wrapMode: Text.Wrap
        textFormat: Text.PlainText
        visible: shortcut.known
        text: shortcut.held
              ? i18n("Meta+D or Alt+Shift+D starts and stops the dictation.")
              : (shortcut.holder.length > 0
                 ? i18n("Alt+Shift+D starts and stops the dictation. Meta+D, its key on ChromeOS, belongs to “%1”.", shortcut.holder)
                 : i18n("Alt+Shift+D starts and stops the dictation. Meta+D, its key on ChromeOS, is free."))
    }

    QQC2.Button {
        visible: shortcut.known && !shortcut.held
        text: shortcut.holder.length > 0 ? i18n("Give Meta+D to the dictation instead") : i18n("Use Meta+D too")
        onClicked: shortcut.claim()
    }

    QQC2.Label {
        Layout.fillWidth: true
        wrapMode: Text.Wrap
        textFormat: Text.PlainText
        visible: shortcut.known
        opacity: 0.7
        text: i18n("Both keys can be changed in System Settings, under Shortcuts.")
    }
}
