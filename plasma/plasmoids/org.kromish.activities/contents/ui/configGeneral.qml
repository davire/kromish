import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts

ColumnLayout {
    property alias cfg_showActivityName: showNameCheck.checked

    QQC2.CheckBox {
        id: showNameCheck
        text: "Afficher le nom de l'activité sur l'étagère (sinon icône seule)"
    }
}
