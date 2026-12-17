import QtQuick
import org.kromish.tray

Item {
    TrayModel { id: tray }
    Repeater {
        id: items
        model: tray
        delegate: Item { required property string title }
    }
    Timer {
        interval: 2500
        running: true
        onTriggered: {
            var titles = []
            for (var i = 0; i < items.count; i++) titles.push(items.itemAt(i).title)
            console.log("TITLES", titles.sort().join(","))
            Qt.quit()
        }
    }
}
