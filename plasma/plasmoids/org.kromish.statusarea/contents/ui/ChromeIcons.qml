pragma ComponentBehavior: Bound

import QtQuick

import org.kromish.tray as Kromish

Canvas {
    id: iconCanvas

    property string name: "settings"
    property color color: Kromish.Theme.text
    property real size: 20
    property int batteryPercent: 100
    property bool batteryCharging: false

    implicitWidth: size
    implicitHeight: size
    width: size
    height: size

    onNameChanged: requestPaint()
    onColorChanged: requestPaint()
    onSizeChanged: requestPaint()
    onBatteryPercentChanged: if (name === "battery") requestPaint()
    onBatteryChargingChanged: if (name === "battery") requestPaint()

    onPaint: {
        var ctx = getContext("2d")
        ctx.reset()
        var s = width / 24.0
        ctx.scale(s, s)
        ctx.strokeStyle = iconCanvas.color
        ctx.fillStyle = iconCanvas.color
        ctx.lineWidth = 1.9
        ctx.lineCap = "round"
        ctx.lineJoin = "round"

        switch (iconCanvas.name) {
        case "wifi":
            ctx.beginPath()
            ctx.arc(12, 18.5, 1.5, 0, Math.PI * 2)
            ctx.fill()
            ctx.beginPath()
            ctx.arc(12, 18.5, 5.5, -Math.PI * 0.78, -Math.PI * 0.22)
            ctx.stroke()
            ctx.beginPath()
            ctx.arc(12, 18.5, 9.5, -Math.PI * 0.78, -Math.PI * 0.22)
            ctx.stroke()
            ctx.beginPath()
            ctx.arc(12, 18.5, 13.5, -Math.PI * 0.78, -Math.PI * 0.22)
            ctx.stroke()
            break
        case "wifi-off":
            ctx.beginPath()
            ctx.arc(12, 18.5, 1.5, 0, Math.PI * 2)
            ctx.fill()
            ctx.beginPath()
            ctx.arc(12, 18.5, 8.5, -Math.PI * 0.75, -Math.PI * 0.25)
            ctx.stroke()
            ctx.beginPath()
            ctx.moveTo(4, 4)
            ctx.lineTo(20, 20)
            ctx.stroke()
            break
        case "wired":
            ctx.strokeRect(9.5, 3.5, 5, 4.5)
            ctx.strokeRect(4.5, 16.5, 4.5, 4)
            ctx.strokeRect(15, 16.5, 4.5, 4)
            ctx.beginPath()
            ctx.moveTo(12, 8)
            ctx.lineTo(12, 12.5)
            ctx.moveTo(6.75, 12.5)
            ctx.lineTo(17.25, 12.5)
            ctx.moveTo(6.75, 12.5)
            ctx.lineTo(6.75, 16.5)
            ctx.moveTo(17.25, 12.5)
            ctx.lineTo(17.25, 16.5)
            ctx.stroke()
            break
        case "bluetooth":
            ctx.beginPath()
            ctx.moveTo(7, 7)
            ctx.lineTo(17, 17)
            ctx.lineTo(12, 22)
            ctx.lineTo(12, 2)
            ctx.lineTo(17, 7)
            ctx.lineTo(7, 17)
            ctx.stroke()
            break
        case "screenshot":
            ctx.strokeRect(4, 5, 16, 14)
            ctx.beginPath()
            ctx.arc(12, 12, 2.5, 0, Math.PI * 2)
            ctx.fill()
            break
        case "dnd":
            ctx.beginPath()
            ctx.arc(12, 12, 9, 0, Math.PI * 2)
            ctx.stroke()
            ctx.beginPath()
            ctx.moveTo(7, 12)
            ctx.lineTo(17, 12)
            ctx.stroke()
            break
        case "cast":
            ctx.beginPath()
            ctx.moveTo(2, 16.1)
            ctx.arc(2, 20, 4, -Math.PI / 2, 0)
            ctx.stroke()
            ctx.beginPath()
            ctx.arc(2, 20, 8, -Math.PI / 2, 0)
            ctx.stroke()
            ctx.beginPath()
            ctx.arc(2, 20, 1.5, 0, Math.PI * 2)
            ctx.fill()
            ctx.beginPath()
            ctx.moveTo(2, 8)
            ctx.lineTo(2, 6)
            ctx.quadraticCurveTo(2, 4, 4, 4)
            ctx.lineTo(20, 4)
            ctx.quadraticCurveTo(22, 4, 22, 6)
            ctx.lineTo(22, 18)
            ctx.quadraticCurveTo(22, 20, 20, 20)
            ctx.lineTo(14, 20)
            ctx.stroke()
            break
        case "focus":
            // Desk lamp / Sans distractions icon
            ctx.beginPath()
            ctx.moveTo(8, 20)
            ctx.lineTo(16, 20)
            ctx.moveTo(12, 20)
            ctx.lineTo(12, 10)
            ctx.lineTo(7, 6)
            ctx.lineTo(16, 4)
            ctx.lineTo(18, 9)
            ctx.lineTo(12, 10)
            ctx.stroke()
            break
        case "quickshare":
            ctx.beginPath()
            ctx.arc(12, 12, 9, 0, Math.PI * 2)
            ctx.stroke()
            ctx.beginPath()
            ctx.moveTo(8, 10)
            ctx.lineTo(16, 10)
            ctx.lineTo(13.5, 7.5)
            ctx.moveTo(16, 14)
            ctx.lineTo(8, 14)
            ctx.lineTo(10.5, 16.5)
            ctx.stroke()
            break
        case "volume":
            ctx.beginPath()
            ctx.moveTo(4, 9.5)
            ctx.lineTo(8.5, 9.5)
            ctx.lineTo(14, 5)
            ctx.lineTo(14, 19)
            ctx.lineTo(8.5, 14.5)
            ctx.lineTo(4, 14.5)
            ctx.closePath()
            ctx.fill()
            ctx.beginPath()
            ctx.arc(14, 12, 4, -0.7, 0.7)
            ctx.stroke()
            ctx.beginPath()
            ctx.arc(14, 12, 7.2, -0.75, 0.75)
            ctx.stroke()
            break
        case "mic":
        case "mic-off":
            // Capsule, cradle and stand; a slash when muted
            ctx.beginPath()
            ctx.moveTo(9.5, 6.5)
            ctx.arc(12, 6.5, 2.5, Math.PI, 0)
            ctx.lineTo(14.5, 11.5)
            ctx.arc(12, 11.5, 2.5, 0, Math.PI)
            ctx.closePath()
            ctx.fill()
            ctx.beginPath()
            ctx.arc(12, 11, 5.5, 0.15 * Math.PI, 0.85 * Math.PI)
            ctx.stroke()
            ctx.beginPath()
            ctx.moveTo(12, 16.5)
            ctx.lineTo(12, 20)
            ctx.moveTo(9, 20)
            ctx.lineTo(15, 20)
            ctx.stroke()
            if (iconCanvas.name === "mic-off") {
                ctx.beginPath()
                ctx.moveTo(5, 4)
                ctx.lineTo(19, 20)
                ctx.stroke()
            }
            break
        case "volume-mute":
            ctx.beginPath()
            ctx.moveTo(4, 9.5)
            ctx.lineTo(8.5, 9.5)
            ctx.lineTo(14, 5)
            ctx.lineTo(14, 19)
            ctx.lineTo(8.5, 14.5)
            ctx.lineTo(4, 14.5)
            ctx.closePath()
            ctx.fill()
            ctx.beginPath()
            ctx.moveTo(17, 9)
            ctx.lineTo(21, 15)
            ctx.moveTo(21, 9)
            ctx.lineTo(17, 15)
            ctx.stroke()
            break
        case "brightness":
            ctx.beginPath()
            ctx.arc(12, 12, 4, 0, Math.PI * 2)
            ctx.stroke()
            for (var i = 0; i < 8; i++) {
                var a = i * Math.PI / 4
                ctx.beginPath()
                ctx.moveTo(12 + Math.cos(a) * 6.8, 12 + Math.sin(a) * 6.8)
                ctx.lineTo(12 + Math.cos(a) * 9.2, 12 + Math.sin(a) * 9.2)
                ctx.stroke()
            }
            break
        case "nightlight":
            ctx.beginPath()
            ctx.arc(12, 12, 7.5, 0.5, Math.PI * 1.7)
            ctx.quadraticCurveTo(11, 13, 12 + Math.cos(0.5) * 7.5, 12 + Math.sin(0.5) * 7.5)
            ctx.stroke()
            break
        case "darkmode":
            ctx.beginPath()
            ctx.arc(12, 12, 8, 0, Math.PI * 2)
            ctx.stroke()
            ctx.beginPath()
            ctx.arc(12, 12, 8, -Math.PI / 2, Math.PI / 2)
            ctx.fill()
            break
        case "power":
            ctx.beginPath()
            ctx.moveTo(12, 3)
            ctx.lineTo(12, 11)
            ctx.stroke()
            ctx.beginPath()
            ctx.arc(12, 13, 7.5, -Math.PI * 0.35, Math.PI * 1.35)
            ctx.stroke()
            break
        case "settings":
            ctx.beginPath()
            ctx.arc(12, 12, 3.2, 0, Math.PI * 2)
            ctx.stroke()
            ctx.beginPath()
            ctx.arc(12, 12, 7.2, 0, Math.PI * 2)
            ctx.stroke()
            for (var j = 0; j < 8; j++) {
                var ang = j * Math.PI / 4
                ctx.beginPath()
                ctx.moveTo(12 + Math.cos(ang) * 7.2, 12 + Math.sin(ang) * 7.2)
                ctx.lineTo(12 + Math.cos(ang) * 9.6, 12 + Math.sin(ang) * 9.6)
                ctx.stroke()
            }
            break
        case "phone":
            ctx.strokeRect(7, 3, 10, 18)
            ctx.beginPath()
            ctx.moveTo(10.5, 18)
            ctx.lineTo(13.5, 18)
            ctx.stroke()
            break
        case "battery":
            ctx.strokeRect(8, 5, 8, 15)
            ctx.fillRect(10, 3, 4, 2)
            var pct = Math.max(0, Math.min(100, iconCanvas.batteryPercent))
            var fillH = 11.5 * (pct / 100.0)
            if (fillH > 0.5) {
                ctx.fillRect(9.5, 18.5 - fillH, 5, fillH)
            }
            if (iconCanvas.batteryCharging) {
                ctx.save()
                ctx.fillStyle = Kromish.Theme.textInverse
                ctx.beginPath()
                ctx.moveTo(12.5, 7)
                ctx.lineTo(10, 12.5)
                ctx.lineTo(12, 12.5)
                ctx.lineTo(11.5, 17)
                ctx.lineTo(14, 11.5)
                ctx.lineTo(12, 11.5)
                ctx.closePath()
                ctx.fill()
                ctx.restore()
            }
            break
        case "calendar":
            ctx.strokeRect(4, 5, 16, 15)
            ctx.beginPath()
            ctx.moveTo(4, 9.5)
            ctx.lineTo(20, 9.5)
            ctx.moveTo(8, 3)
            ctx.lineTo(8, 6)
            ctx.moveTo(16, 3)
            ctx.lineTo(16, 6)
            ctx.stroke()
            break
        case "back":
            ctx.beginPath()
            ctx.moveTo(15, 6)
            ctx.lineTo(9, 12)
            ctx.lineTo(15, 18)
            ctx.stroke()
            break
        case "forward":
            ctx.beginPath()
            ctx.moveTo(9, 6)
            ctx.lineTo(15, 12)
            ctx.lineTo(9, 18)
            ctx.stroke()
            break
        case "up":
            ctx.beginPath()
            ctx.moveTo(6, 15)
            ctx.lineTo(12, 9)
            ctx.lineTo(18, 15)
            ctx.stroke()
            break
        case "down":
            ctx.beginPath()
            ctx.moveTo(6, 9)
            ctx.lineTo(12, 15)
            ctx.lineTo(18, 9)
            ctx.stroke()
            break
        case "check":
            ctx.beginPath()
            ctx.arc(12, 12, 9, 0, Math.PI * 2)
            ctx.stroke()
            ctx.beginPath()
            ctx.moveTo(8, 12)
            ctx.lineTo(11, 15)
            ctx.lineTo(16.5, 9.5)
            ctx.stroke()
            break
        case "captions":
            ctx.strokeRect(3, 5, 18, 14)
            ctx.beginPath()
            ctx.moveTo(7, 11)
            ctx.lineTo(11, 11)
            ctx.moveTo(13, 11)
            ctx.lineTo(17, 11)
            ctx.moveTo(7, 15)
            ctx.lineTo(13, 15)
            ctx.stroke()
            break
        case "clipboard":
            ctx.strokeRect(6, 5, 12, 15)
            ctx.strokeRect(9, 3, 6, 3)
            ctx.beginPath()
            ctx.moveTo(9, 10.5)
            ctx.lineTo(15, 10.5)
            ctx.moveTo(9, 14.5)
            ctx.lineTo(13.5, 14.5)
            ctx.stroke()
            break
        case "music":
            ctx.beginPath()
            ctx.arc(8, 17, 3, 0, Math.PI * 2)
            ctx.stroke()
            ctx.beginPath()
            ctx.arc(17, 15.5, 3, 0, Math.PI * 2)
            ctx.stroke()
            ctx.beginPath()
            ctx.moveTo(11, 17)
            ctx.lineTo(11, 5.5)
            ctx.lineTo(20, 4)
            ctx.lineTo(20, 15.5)
            ctx.stroke()
            break
        case "play":
            ctx.beginPath()
            ctx.moveTo(8, 5.5)
            ctx.lineTo(19, 12)
            ctx.lineTo(8, 18.5)
            ctx.closePath()
            ctx.fill()
            break
        case "pause":
            ctx.fillRect(7.5, 5.5, 3.2, 13)
            ctx.fillRect(13.3, 5.5, 3.2, 13)
            break
        case "prev":
            ctx.fillRect(6, 6, 2.2, 12)
            ctx.beginPath()
            ctx.moveTo(18, 6)
            ctx.lineTo(10, 12)
            ctx.lineTo(18, 18)
            ctx.closePath()
            ctx.fill()
            break
        case "next":
            ctx.fillRect(15.8, 6, 2.2, 12)
            ctx.beginPath()
            ctx.moveTo(6, 6)
            ctx.lineTo(14, 12)
            ctx.lineTo(6, 18)
            ctx.closePath()
            ctx.fill()
            break
        case "caffeine":
            // Coffee cup / keep-awake icon
            ctx.beginPath()
            ctx.moveTo(5, 9)
            ctx.lineTo(16, 9)
            ctx.lineTo(15, 17)
            ctx.quadraticCurveTo(14.5, 19, 10.5, 19)
            ctx.quadraticCurveTo(6.5, 19, 6, 17)
            ctx.closePath()
            ctx.stroke()
            ctx.beginPath()
            ctx.arc(16, 12.5, 2.5, -Math.PI / 2, Math.PI / 2)
            ctx.stroke()
            ctx.beginPath()
            ctx.moveTo(8, 5.5)
            ctx.lineTo(8, 7)
            ctx.moveTo(11, 4.5)
            ctx.lineTo(11, 7)
            ctx.moveTo(14, 5.5)
            ctx.lineTo(14, 7)
            ctx.stroke()
            break
        case "tote":
            ctx.strokeRect(4, 5, 16, 14)
            ctx.beginPath()
            ctx.moveTo(12, 8)
            ctx.lineTo(12, 14)
            ctx.moveTo(9, 11.5)
            ctx.lineTo(12, 14.5)
            ctx.lineTo(15, 11.5)
            ctx.stroke()
            break
        case "vpn":
        case "lock":
            // Padlock body
            ctx.beginPath()
            ctx.roundedRect(5, 10, 14, 10, 2, 2)
            ctx.stroke()
            // Shackle
            ctx.beginPath()
            ctx.arc(12, 10, 4, Math.PI, 0, false)
            ctx.stroke()
            // Keyhole dot
            ctx.beginPath()
            ctx.arc(12, 15, 1.4, 0, Math.PI * 2)
            ctx.fill()
            break
        default:
            ctx.beginPath()
            ctx.arc(12, 12, 8, 0, Math.PI * 2)
            ctx.stroke()
            break
        }
    }
}
