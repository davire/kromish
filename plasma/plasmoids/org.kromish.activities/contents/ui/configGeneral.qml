import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts

ColumnLayout {
    property alias cfg_showActivityName: showNameCheck.checked

    QQC2.CheckBox {
        id: showNameCheck
        text: i18n("Show the activity name on the shelf (otherwise the icon only)")
    }
}
