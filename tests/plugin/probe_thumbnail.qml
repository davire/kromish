import QtQuick
import org.kromish.tray as Kromish

// Built like ToteView: the registrar comes first, the thumbnails in a list after it.
// QML completes objects in reverse order of creation, so the list asks for images first.
Item {
    Kromish.ThumbnailRegistrar { id: thumbRegistrar }

    Repeater {
        id: thumbs
        model: [Qt.application.arguments[Qt.application.arguments.indexOf("--") + 1]]
        delegate: Image {
            required property string modelData
            asynchronous: true
            sourceSize.width: 64
            sourceSize.height: 64
            source: thumbRegistrar.ready ? "image://kromishthumb/" + encodeURIComponent(modelData) : ""
        }
    }

    Timer {
        interval: 4000
        running: true
        onTriggered: {
            var image = thumbs.itemAt(0)
            console.log("THUMB", image.status === Image.Ready ? "ready" : "status-" + image.status)
            console.log("KINDS", thumbRegistrar.canThumbnail(thumbs.model[0]), thumbRegistrar.canThumbnail("file:///usr/share/applications/org.kde.dolphin.desktop"), thumbRegistrar.canThumbnail("https://example.org/a.png"))
            Qt.quit()
        }
    }
}
