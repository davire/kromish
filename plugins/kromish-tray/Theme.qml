pragma Singleton

import QtQuick

import org.kde.kirigami as Kirigami

// Every colour of the interface, named by role, for the light and dark themes.
// The widgets set isDark from the Plasma theme, and the accent colours from the wallpaper.
QtObject {
    property bool isDark: false

    // In tablet mode, as KWin sets it, small buttons grow to the size of a finger
    readonly property bool touch: Kirigami.Settings.tabletMode
    function hit(size) {
        return touch ? Math.max(size, 40) : size
    }

    // Dynamic accent, as computed for the light theme
    property color accentSoft: "#A8C7FA"
    property color accentInk: "#041E49"
    property color accentStrong: "#0B57D0"

    // Surfaces
    readonly property color surface: isDark ? "#202124" : "#F0F4F9"
    readonly property color card: isDark ? "#282A2E" : "#F8FAFD"
    readonly property color field: isDark ? "#1E1F22" : "#FFFFFF"
    readonly property color control: isDark ? "#333538" : "#E6EBF1"
    readonly property color controlHover: isDark ? "#44474B" : "#DCE2E9"
    readonly property color pill: isDark ? "#333538" : "#DCE2E9"
    readonly property color pillHover: isDark ? "#44474B" : "#D0D7E0"
    readonly property color hover: isDark ? "#3C4043" : "#E1E6EC"
    readonly property color selection: isDark ? "#394457" : "#E8F0FE"
    readonly property color inactive: isDark ? "#5F6368" : "#C4C7C5"
    readonly property color outline: isDark ? "#3C4043" : "#DDE3EA"

    // Text and icons
    readonly property color text: isDark ? "#E3E3E3" : "#1F1F1F"
    readonly property color textSecondary: isDark ? "#C4C7C5" : "#444746"
    readonly property color textMuted: isDark ? "#9AA0A6" : "#5F6368"
    readonly property color textDisabled: isDark ? "#8E918F" : "#747775"
    readonly property color textInverse: isDark ? "#202124" : "#FFFFFF" // on a shape filled with the text colour

    // Accent: a filled active control and what is drawn on it
    readonly property color accent: isDark ? Qt.darker(accentStrong, 1.35) : accentSoft
    readonly property color accentText: isDark ? accentSoft : accentInk
    // Primary: links, marks and main buttons, and what is drawn on them
    readonly property color primary: isDark ? accentSoft : accentStrong
    readonly property color primaryHover: isDark ? Qt.lighter(accentSoft, 1.08) : Qt.darker(accentStrong, 1.25)
    readonly property color primaryText: isDark ? accentInk : "#FFFFFF"

    readonly property color success: isDark ? "#81C995" : "#137333"
    readonly property color attention: isDark ? "#FDBA4D" : "#E8710A" // something is waiting for the user
    readonly property color danger: isDark ? "#F2B8B5" : "#B3261E"
}
