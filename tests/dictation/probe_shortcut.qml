import QtQuick
import org.kromish.tray

// What the settings page of the dictation does: says who holds Meta+D, and moves it when asked
// (run with "claim" as argument).
Item {
    DictationShortcut { id: shortcut }

    function report(label) { console.log("SHORTCUT", label, "known=" + shortcut.known, "held=" + shortcut.held, "holder=" + shortcut.holder) }

    Timer { interval: 700; running: true; onTriggered: { parent.report("before"); if (Qt.application.arguments.indexOf("claim") >= 0) shortcut.claim() } }
    Timer { interval: 1500; running: true; onTriggered: { parent.report("after"); Qt.quit() } }
}
