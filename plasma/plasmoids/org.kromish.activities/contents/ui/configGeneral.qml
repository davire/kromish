import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts

ColumnLayout {
    property alias cfg_showActivityName: showNameCheck.checked
    property alias cfg_showDesktopIndicator: showDesktopCheck.checked
    property alias cfg_showDesktopName: showDesktopNameCheck.checked
    property alias cfg_showDesktopNumber: showDesktopNumberCheck.checked
    property int cfg_desktopRows: 0

    QQC2.CheckBox {
        id: showNameCheck
        text: i18n("Show the activity name on the shelf (otherwise the icon only)")
    }

    QQC2.CheckBox {
        id: showDesktopCheck
        Layout.topMargin: 8
        text: i18n("Show virtual desktops in the pill")
    }

    QQC2.CheckBox {
        id: showDesktopNameCheck
        Layout.leftMargin: 24
        enabled: showDesktopCheck.checked
        text: i18n("Show the virtual desktop name")
    }

    QQC2.CheckBox {
        id: showDesktopNumberCheck
        Layout.leftMargin: 24
        enabled: showDesktopCheck.checked
        text: i18n("Show the virtual desktop number")
    }

    RowLayout {
        Layout.leftMargin: 24
        Layout.topMargin: 4
        enabled: showDesktopCheck.checked
        spacing: 8

        QQC2.Label {
            text: i18n("Desktop grid rows:")
        }

        QQC2.ComboBox {
            id: rowsCombo
            model: [
                i18n("Auto (follow KWin)"),
                i18n("1 row"),
                i18n("2 rows"),
                i18n("3 rows")
            ]
            currentIndex: Math.min(3, Math.max(0, cfg_desktopRows))
            onActivated: cfg_desktopRows = currentIndex
        }
    }
}
