pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts

import org.kde.kirigami as Kirigami
import org.kde.notificationmanager as NMNotifications

import org.kromish.tray as Kromish

Item {
    id: notifRoot

    required property var notificationsModel
    required property var opener // NotificationOpener
    property bool shown: false
    signal closeRequested()
    property date nowTime: new Date()

    onShownChanged: {
        if (shown) nowTime = new Date()
    }

    Timer {
        interval: 30000
        running: notifRoot.shown
        repeat: true
        onTriggered: notifRoot.nowTime = new Date()
    }

    function relativeTime(createdDate) {
        if (!createdDate || isNaN(createdDate.getTime())) return i18n("now")
        var diffSec = Math.max(0, Math.floor((nowTime.getTime() - createdDate.getTime()) / 1000))
        if (diffSec < 60) return i18n("now")
        var mins = Math.floor(diffSec / 60)
        if (mins < 60) return i18n("%1 m", mins)
        var hrs = Math.floor(mins / 60)
        if (hrs < 24) return i18n("%1 h", hrs)
        return i18n("%1 d", Math.floor(hrs / 24))
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 10

        Text {
            visible: notifRoot.notificationsModel.notifCount === 0
            Layout.fillWidth: true
            Layout.fillHeight: true
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            text: i18n("No notifications")
            font.pixelSize: 14
            color: Kromish.Theme.textMuted
        }

        ListView {
            id: notifList
            Layout.fillWidth: true
            Layout.fillHeight: true
            visible: notifRoot.notificationsModel.notifCount > 0
            clip: true
            spacing: 8
            model: notifRoot.notificationsModel

            delegate: Rectangle {
                id: notifCard
                required property int index
                required property var model

                property bool cardExpanded: false
                readonly property string appName: model.applicationName || i18n("System")
                readonly property string appIcon: model.applicationIconName || "notifications"
                readonly property string cardSummary: model.summary || ""
                readonly property string cardBody: model.body || ""
                readonly property var cardActions: model.actionNames || []
                readonly property var cardActionLabels: model.actionLabels || []

                width: notifList.width
                implicitHeight: cardCol.implicitHeight + 24
                radius: 18
                color: openHover.hovered ? Kromish.Theme.control : Kromish.Theme.card

                // Swiped sideways, by a finger or the held button, the card fades and goes away
                property real swipeX: 0
                transform: Translate { x: notifCard.swipeX }
                opacity: 1 - 0.8 * Math.min(1, Math.abs(swipeX) / width)

                function dismiss() {
                    notifRoot.notificationsModel.close(notifRoot.notificationsModel.index(index, 0))
                }

                // Handlers of the card itself, not areas over it: they share the press, so a tap opens
                // the notification and a sideways move swipes it. The buttons keep their own clicks.
                DragHandler {
                    target: null
                    yAxis.enabled: false
                    onActiveTranslationChanged: if (active) notifCard.swipeX = activeTranslation.x
                    onActiveChanged: {
                        if (active) {
                            swipeBack.stop()
                            return
                        }
                        var fast = Math.abs(centroid.velocity.x) > 900 && centroid.velocity.x * notifCard.swipeX > 0
                        if (fast || Math.abs(notifCard.swipeX) > notifCard.width * 0.35) {
                            swipeAway.to = (notifCard.swipeX < 0 ? -1.2 : 1.2) * notifCard.width
                            swipeAway.start()
                        } else {
                            swipeBack.start()
                        }
                    }
                }
                HoverHandler {
                    id: openHover
                    enabled: notifRoot.opener.canOpen(notifCard.model)
                    cursorShape: Qt.PointingHandCursor
                }
                TapHandler {
                    enabled: openHover.enabled
                    onTapped: {
                        notifRoot.closeRequested()
                        notifRoot.opener.open(notifCard.index, notifCard.model)
                    }
                }
                NumberAnimation {
                    id: swipeAway
                    target: notifCard
                    property: "swipeX"
                    duration: Kirigami.Units.shortDuration
                    easing.type: Easing.InCubic
                    onFinished: notifCard.dismiss()
                }
                NumberAnimation {
                    id: swipeBack
                    target: notifCard
                    property: "swipeX"
                    to: 0
                    duration: Kirigami.Units.longDuration
                    easing.type: Easing.OutCubic
                }

                ColumnLayout {
                    id: cardCol
                    anchors.fill: parent
                    anchors.margins: 12
                    spacing: 6

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        Kirigami.Icon {
                            Layout.preferredWidth: 18
                            Layout.preferredHeight: 18
                            source: appIcon
                        }
                        Text {
                            Layout.fillWidth: true
                            textFormat: Text.PlainText
                            text: appName + " • " + notifRoot.relativeTime(model.created)
                            font.pixelSize: 11
                            color: Kromish.Theme.textSecondary
                            elide: Text.ElideRight
                        }
                        Rectangle {
                            Layout.preferredWidth: 24; Layout.preferredHeight: 24; radius: 12
                            visible: cardBody.length > 60
                            color: expMouse.containsMouse ? Kromish.Theme.hover : "transparent"
                            ChromeIcons {
                                anchors.centerIn: parent
                                name: cardExpanded ? "up" : "down"
                                size: 12
                                color: Kromish.Theme.textSecondary
                            }
                            MouseArea {
                                id: expMouse
                                anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: cardExpanded = !cardExpanded
                            }
                        }
                        Rectangle {
                            Layout.preferredWidth: 24; Layout.preferredHeight: 24; radius: 12
                            color: dismissMouse.containsMouse ? Kromish.Theme.hover : "transparent"
                            Text { anchors.centerIn: parent; text: "✕"; font.pixelSize: 11; color: Kromish.Theme.textSecondary }
                            MouseArea {
                                id: dismissMouse
                                anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: notifCard.dismiss()
                            }
                        }
                    }

                    Text {
                        Layout.fillWidth: true
                        textFormat: Text.PlainText
                        text: cardSummary
                        font.pixelSize: 13
                        font.weight: Font.Medium
                        color: Kromish.Theme.text
                        wrapMode: Text.WordWrap
                        visible: text.length > 0
                    }

                    Text {
                        Layout.fillWidth: true
                        text: cardBody
                        textFormat: Text.StyledText // markup cleaned by the notification service
                        font.pixelSize: 12
                        color: Kromish.Theme.textSecondary
                        wrapMode: Text.WordWrap
                        maximumLineCount: cardExpanded ? 12 : 2
                        elide: Text.ElideRight
                        visible: text.length > 0
                    }

                    // Action Buttons Row
                    Flow {
                        Layout.fillWidth: true
                        spacing: 8
                        visible: cardActions.length > 0

                        Repeater {
                            model: cardActions.length
                            delegate: Rectangle {
                                required property int index
                                readonly property int actIdx: index
                                width: actLbl.implicitWidth + 16
                                height: 28
                                radius: 14
                                color: actMouse.containsMouse ? Kromish.Theme.hover : "transparent"
                                Text {
                                    id: actLbl
                                    anchors.centerIn: parent
                                    textFormat: Text.PlainText
                                    text: (actIdx < cardActionLabels.length && cardActionLabels[actIdx]) ? cardActionLabels[actIdx] : cardActions[actIdx]
                                    font.pixelSize: 12
                                    font.weight: Font.Medium
                                    color: Kromish.Theme.primary
                                }
                                MouseArea {
                                    id: actMouse
                                    anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        var mIdx = notifRoot.notificationsModel.index(notifCard.index, 0)
                                        notifRoot.notificationsModel.invokeAction(mIdx, cardActions[actIdx])
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        // Bottom "Tout effacer" bar
        RowLayout {
            Layout.fillWidth: true
            visible: notifRoot.notificationsModel.notifCount > 0
            Item { Layout.fillWidth: true }
            Rectangle {
                Layout.preferredWidth: clearLabel.implicitWidth + 24
                Layout.preferredHeight: 32
                radius: 16
                color: clearAllMouse.containsMouse ? Kromish.Theme.controlHover : "transparent"
                Text {
                    id: clearLabel
                    anchors.centerIn: parent
                    text: i18n("Clear all")
                    font.pixelSize: 13
                    font.weight: Font.Medium
                    color: Kromish.Theme.primary
                }
                MouseArea {
                    id: clearAllMouse
                    anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        for (var i = notifRoot.notificationsModel.rowCount() - 1; i >= 0; i--) {
                            notifRoot.notificationsModel.close(notifRoot.notificationsModel.index(i, 0))
                        }
                        notifRoot.notificationsModel.clear(NMNotifications.Notifications.ClearExpired)
                    }
                }
            }
        }
    }
}
