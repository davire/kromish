import QtQuick

import org.kde.plasma.private.brightnesscontrolplugin as Brightness

// Brightness of the screens: each one, or all together with their differences kept.
// Values are ratios, from 0 to 1.
Item {
    id: control

    // [{ displayName, label, ratio, maxBrightness }]
    readonly property var screens: {
        var list = []
        for (var i = 0; i < displays.count; i++) {
            var screen = displays.objectAt(i)
            if (screen && screen.maxBrightness > 0) {
                list.push({
                    displayName: screen.displayName,
                    internal: screen.isInternal,
                    name: screen.label, // from the EDID, for pairing with KScreen
                    label: screen.isInternal ? i18n("Built-in screen") : screen.label,
                    ratio: screen.brightness / screen.maxBrightness,
                    maxBrightness: screen.maxBrightness
                })
            }
        }
        return list
    }
    readonly property bool available: screens.length > 0
    readonly property real average: available ? screens.reduce((sum, screen) => sum + screen.ratio, 0) / screens.length : 0

    // Low enough for the night, never a black screen
    readonly property real lowest: 0.05

    visible: false

    Brightness.ScreenBrightnessControl { id: backend }

    Instantiator {
        id: displays
        model: backend.displays
        delegate: QtObject {
            required property string displayName
            required property string label
            required property bool isInternal
            required property int brightness
            required property int maxBrightness
        }
    }

    function set(screen, ratio) {
        backend.setBrightness(screen.displayName, Math.round(Math.max(lowest, Math.min(1, ratio)) * screen.maxBrightness))
    }

    // A drag starts from fixed values: adding up its steps would lose the differences at the ends of the scale
    property var grabbed: []

    function grab() {
        grabbed = screens
    }

    function setAll(ratio) {
        var start = grabbed.reduce((sum, screen) => sum + screen.ratio, 0) / Math.max(1, grabbed.length)
        grabbed.forEach(screen => set(screen, screen.ratio + ratio - start))
    }
}
