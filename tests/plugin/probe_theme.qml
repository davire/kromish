import QtQuick
import org.kromish.tray

// Contrast of each text colour on the backgrounds it is used on, in both themes
Item {
    readonly property var pairs: ({
        text: ["surface", "card", "field", "control", "controlHover", "pill", "pillHover", "hover", "selection"],
        textSecondary: ["surface", "card", "control"],
        textMuted: ["surface", "card"],
        textInverse: ["text"],
        accentText: ["accent"],
        primary: ["surface", "card"],
        primaryText: ["primary", "primaryHover"],
        success: ["card"],
        danger: ["card"]
    })

    function luminance(color) {
        function channel(value) { return value <= 0.04045 ? value / 12.92 : Math.pow((value + 0.055) / 1.055, 2.4) }
        return 0.2126 * channel(color.r) + 0.7152 * channel(color.g) + 0.0722 * channel(color.b)
    }

    function contrast(a, b) {
        var tones = [luminance(a), luminance(b)].sort((x, y) => y - x)
        return (tones[0] + 0.05) / (tones[1] + 0.05)
    }

    Component.onCompleted: {
        for (var dark of [false, true]) {
            Theme.isDark = dark
            for (var front in pairs) {
                for (var back of pairs[front]) {
                    console.log("CONTRAST", dark ? "dark" : "light", front, back, contrast(Theme[front], Theme[back]).toFixed(2))
                }
            }
        }
        Qt.callLater(Qt.quit)
    }
}
