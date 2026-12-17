import QtQuick
import org.kromish.tray

Item {
    property real lastTick: Date.now()
    property real longestFreeze: 0

    TrayModel {
        id: tray
        onWifiNetworksChanged: console.log("NETWORKS", wifiNetworks.map(n => n.ssid + "/" + n.secured).join("|"))
        onWifiScanningChanged: if (!wifiScanning) finish.start()
    }

    // Would stop ticking if the interface were blocked
    Timer {
        interval: 20
        repeat: true
        running: true
        onTriggered: {
            parent.longestFreeze = Math.max(parent.longestFreeze, Date.now() - parent.lastTick)
            parent.lastTick = Date.now()
        }
    }
    Timer { interval: 500; running: true; onTriggered: { parent.longestFreeze = 0; tray.refreshWifiNetworks() } }
    Timer { id: finish; interval: 50; onTriggered: { console.log("FREEZE", Math.round(parent.longestFreeze)); Qt.quit() } }
}
