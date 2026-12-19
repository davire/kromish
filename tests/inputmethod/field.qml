// A window with one text field that has the keyboard. Prints what the field holds, and the text
// being composed in it, at each change: the test reads them on stdout.
import QtQuick

Window {
    width: 600
    height: 120
    visible: true
    color: "white"

    TextInput {
        id: field
        anchors.fill: parent
        anchors.margins: 30
        font.pixelSize: 28
        focus: true
        onTextChanged: print("TEXT[" + text + "]")
        onPreeditTextChanged: print("PREEDIT[" + preeditText + "]")
    }
}
