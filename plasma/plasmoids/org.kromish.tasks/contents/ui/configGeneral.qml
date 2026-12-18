import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

// Settings of the task bar. Its shortcuts are in System Settings → Shortcuts → Kromish Taskbar.
Kirigami.FormLayout {
    property alias cfg_showAllActivities: activitiesCheck.checked
    property alias cfg_showDesktopNumber: desktopNumberCheck.checked
    property bool cfg_newWindowOnNumberShortcut

    QQC2.CheckBox {
        id: activitiesCheck
        Kirigami.FormData.label: i18n("Windows:")
        text: i18n("Show the windows of every activity, not only the current one")
    }
    QQC2.CheckBox {
        id: desktopNumberCheck
        text: i18n("Show the number of the virtual desktop of a window open elsewhere")
    }

    Item { Kirigami.FormData.isSection: true }

    QQC2.RadioButton {
        Kirigami.FormData.label: i18n("Meta and a number:")
        text: i18n("Start a new window of the application")
        checked: cfg_newWindowOnNumberShortcut
        onToggled: if (checked) cfg_newWindowOnNumberShortcut = true
    }
    QQC2.RadioButton {
        text: i18n("Do as a click: show its window, or start it")
        checked: !cfg_newWindowOnNumberShortcut
        onToggled: if (checked) cfg_newWindowOnNumberShortcut = false
    }
}
