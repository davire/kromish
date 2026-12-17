import QtQuick

import org.kde.kirigami as Kirigami
import org.kde.plasma.plasmoid

// Icon of a tray application: grey by default, in colour when the user chose so for this
// application, or while it asks for attention.
Item {
    id: trayIcon

    required property string itemId
    required property string iconName
    required property string iconDataUrl
    required property string iconColorDataUrl
    required property bool alerting

    readonly property bool colored: alerting || (Plasmoid.configuration.coloredTrayIds || []).indexOf(itemId) !== -1

    Image {
        anchors.fill: parent
        visible: trayIcon.iconDataUrl !== ""
        source: trayIcon.colored ? trayIcon.iconColorDataUrl : trayIcon.iconDataUrl
        fillMode: Image.PreserveAspectFit
        smooth: true
    }

    Kirigami.Icon {
        anchors.fill: parent
        visible: trayIcon.iconDataUrl === ""
        source: trayIcon.iconName !== "" ? trayIcon.iconName : "application-x-executable"
    }
}
