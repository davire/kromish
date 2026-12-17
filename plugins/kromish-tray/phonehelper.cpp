#include "phonehelper.h"

#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusPendingCall>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QVariantMap>

namespace {
constexpr auto kKdeConnectService = "org.kde.kdeconnect";
} // namespace

PhoneHelper::PhoneHelper(QObject *parent)
    : QObject(parent)
{
}

void PhoneHelper::ensureSubscribed(const QString &deviceId)
{
    if (deviceId.isEmpty() || m_subscribed.contains(deviceId)) return;
    m_subscribed.insert(deviceId);

    const QString path = QStringLiteral("/modules/kdeconnect/devices/%1/connectivity_report").arg(deviceId);
    QDBusConnection::sessionBus().connect(
        QString::fromLatin1(kKdeConnectService),
        path,
        QStringLiteral("org.kde.kdeconnect.device.connectivity_report"),
        QStringLiteral("refreshed"),
        this,
        SLOT(onConnectivityRefreshed(QString,int))
    );
}

void PhoneHelper::onConnectivityRefreshed(const QString &type, int strength)
{
    // Re-query any known devices asynchronously, or parse the sender path if needed.
    const auto keys = m_subscribed;
    for (const QString &id : keys) {
        refreshConnectivity(id);
    }
    Q_UNUSED(type)
    Q_UNUSED(strength)
}

void PhoneHelper::refreshConnectivity(const QString &deviceId)
{
    if (deviceId.isEmpty()) return;
    ensureSubscribed(deviceId);

    const QString path = QStringLiteral("/modules/kdeconnect/devices/%1/connectivity_report").arg(deviceId);
    QDBusMessage msg = QDBusMessage::createMethodCall(
        QString::fromLatin1(kKdeConnectService),
        path,
        QStringLiteral("org.freedesktop.DBus.Properties"),
        QStringLiteral("GetAll")
    );
    msg << QStringLiteral("org.kde.kdeconnect.device.connectivity_report");

    auto *watcher = new QDBusPendingCallWatcher(QDBusConnection::sessionBus().asyncCall(msg), this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this, [this, watcher, deviceId]() {
        watcher->deleteLater();
        QDBusPendingReply<QVariantMap> reply = *watcher;
        if (reply.isError()) return;

        const QVariantMap props = reply.value();
        ConnectivityInfo info;
        info.type = props.value(QStringLiteral("cellularNetworkType")).toString();
        info.strength = props.value(QStringLiteral("cellularNetworkStrength"), -1).toInt();
        info.icon = props.value(QStringLiteral("iconName")).toString();
        m_connectivity.insert(deviceId, info);
        emit connectivityUpdated(deviceId);
    });
}

QString PhoneHelper::networkType(const QString &deviceId) const
{
    return m_connectivity.value(deviceId).type;
}

int PhoneHelper::networkStrength(const QString &deviceId) const
{
    return m_connectivity.value(deviceId).strength;
}

QString PhoneHelper::networkIcon(const QString &deviceId) const
{
    return m_connectivity.value(deviceId).icon;
}

void PhoneHelper::sendText(const QString &deviceId, const QString &text)
{
    if (deviceId.isEmpty() || text.isEmpty()) return;
    const QString path = QStringLiteral("/modules/kdeconnect/devices/%1/share").arg(deviceId);
    QDBusMessage msg = QDBusMessage::createMethodCall(
        QString::fromLatin1(kKdeConnectService),
        path,
        QStringLiteral("org.kde.kdeconnect.device.share"),
        QStringLiteral("shareText")
    );
    msg << text;
    QDBusConnection::sessionBus().asyncCall(msg);
}

void PhoneHelper::sendTextToDefaultPhone(const QString &text)
{
    if (text.isEmpty()) return;
    QDBusMessage msg = QDBusMessage::createMethodCall(
        QString::fromLatin1(kKdeConnectService),
        QStringLiteral("/modules/kdeconnect"),
        QStringLiteral("org.kde.kdeconnect.daemon"),
        QStringLiteral("devices")
    );
    msg << true << true; // onlyPaired, onlyReachable
    auto *watcher = new QDBusPendingCallWatcher(QDBusConnection::sessionBus().asyncCall(msg), this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this, [this, watcher, text]() {
        watcher->deleteLater();
        QDBusPendingReply<QStringList> reply = *watcher;
        if (reply.isError() || reply.value().isEmpty()) return;
        sendText(reply.value().first(), text);
    });
}

void PhoneHelper::sendClipboard(const QString &deviceId)
{
    if (deviceId.isEmpty()) return;
    const QString path = QStringLiteral("/modules/kdeconnect/devices/%1/clipboard").arg(deviceId);
    QDBusMessage msg = QDBusMessage::createMethodCall(
        QString::fromLatin1(kKdeConnectService),
        path,
        QStringLiteral("org.kde.kdeconnect.device.clipboard"),
        QStringLiteral("sendClipboard")
    );
    QDBusConnection::sessionBus().asyncCall(msg);
}
