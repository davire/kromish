import QtQuick

// The outlined microphone of the dictation, drawn rather than taken from an icon theme: it must
// look the same on the Shelf and on the button of the view, whatever the theme provides.
// Listening, it becomes the square that stops; crossed out, something is missing to dictate.
Canvas {
    id: glyph

    property color color: "black"
    property bool recording: false
    property bool ready: true

    width: 18
    height: 18

    onColorChanged: requestPaint()
    onRecordingChanged: requestPaint()
    onReadyChanged: requestPaint()

    onPaint: {
        var ctx = getContext("2d")
        ctx.reset()
        ctx.scale(width / 18, height / 18)
        ctx.strokeStyle = glyph.color
        ctx.fillStyle = glyph.color
        ctx.lineWidth = 1.6
        ctx.lineCap = "round"
        ctx.lineJoin = "round"

        if (glyph.recording) {
            ctx.beginPath()
            ctx.roundedRect(5, 5, 8, 8, 1.5, 1.5)
            ctx.fill()
            return
        }

        // Capsule
        ctx.beginPath()
        ctx.roundedRect(6.5, 2.2, 5, 8.2, 2.5, 2.5)
        ctx.stroke()

        // Cradle
        ctx.beginPath()
        ctx.arc(9, 8.2, 4.9, 0.08 * Math.PI, 0.92 * Math.PI, false)
        ctx.stroke()

        // Stem
        ctx.beginPath()
        ctx.moveTo(9, 13.1)
        ctx.lineTo(9, 16.0)
        ctx.stroke()

        if (!glyph.ready) {
            ctx.beginPath()
            ctx.moveTo(3.5, 15.0)
            ctx.lineTo(14.5, 3.0)
            ctx.stroke()
        }
    }
}
