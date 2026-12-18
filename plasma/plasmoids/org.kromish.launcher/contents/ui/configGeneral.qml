import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

// Settings of the launcher
Kirigami.FormLayout {
    property alias cfg_showRecentFiles: recentCheck.checked
    property alias cfg_recentFilesCount: recentSpin.value
    property alias cfg_gridColumns: columnsSpin.value

    QQC2.CheckBox {
        id: recentCheck
        Kirigami.FormData.label: i18n("Recent files:")
        text: i18n("Show \"Pick up where you left off\"")
    }
    QQC2.SpinBox {
        id: recentSpin
        Kirigami.FormData.label: i18n("Files shown:")
        enabled: recentCheck.checked
        from: 2
        to: 10
        stepSize: 2 // two by row
    }

    Item { Kirigami.FormData.isSection: true }

    QQC2.SpinBox {
        id: columnsSpin
        Kirigami.FormData.label: i18n("Columns of applications:")
        from: 4
        to: 8
    }
}
