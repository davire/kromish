// SPDX-License-Identifier: GPL-3.0-or-later
#include "dictationshortcut.h"

#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>

namespace
{
QDBusPendingCall accel(const QString &method, const QVariantList &arguments)
{
    QDBusMessage msg = QDBusMessage::createMethodCall(
        QStringLiteral("org.kde.kglobalaccel"), QStringLiteral("/kglobalaccel"), QStringLiteral("org.kde.KGlobalAccel"), method);
    msg.setArguments(arguments);
    return QDBusConnection::sessionBus().asyncCall(msg);
}
}

DictationShortcut::DictationShortcut(QObject *parent)
    : QObject(parent)
{
    refresh();
}

void DictationShortcut::refresh()
{
    auto *watcher = new QDBusPendingCallWatcher(accel(QStringLiteral("action"), {preferredKey()}), this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this, [this](QDBusPendingCallWatcher *w) {
        w->deleteLater();
        const QDBusPendingReply<QStringList> reply = *w;
        if (reply.isError()) return; // no shortcut service: nothing is known, nothing is offered
        const QStringList id = reply.value();
        const bool ours = id.size() >= 2 && id.at(0) == actionId().at(0) && id.at(1) == actionId().at(1);
        m_held = ours;
        m_holderId = (ours || id.size() != 4) ? QStringList() : id;
        m_known = true;
        emit changed();
    });
}

void DictationShortcut::claim()
{
    if (!m_known || m_held) return;
    if (m_holderId.isEmpty()) {
        give();
        return;
    }
    // The holder keeps its other keys: only Meta+D leaves it
    const QStringList holderId = m_holderId;
    auto *watcher = new QDBusPendingCallWatcher(accel(QStringLiteral("shortcut"), {holderId}), this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this, [this, holderId](QDBusPendingCallWatcher *w) {
        w->deleteLater();
        const QDBusPendingReply<QList<int>> reply = *w;
        if (reply.isError()) return;
        QList<int> keys = reply.value();
        keys.removeAll(preferredKey());
        auto *setWatcher = new QDBusPendingCallWatcher(accel(QStringLiteral("setForeignShortcut"), {holderId, QVariant::fromValue(keys)}), this);
        connect(setWatcher, &QDBusPendingCallWatcher::finished, this, [this](QDBusPendingCallWatcher *sw) {
            sw->deleteLater();
            give();
        });
    });
}

void DictationShortcut::give()
{
    // setPresent grabs the keys; noAutoloading replaces those recorded for the action
    constexpr uint setPresent = 2;
    constexpr uint noAutoloading = 4;
    const QList<int> keys{preferredKey(), fallbackKey()};
    auto *watcher = new QDBusPendingCallWatcher(accel(QStringLiteral("setShortcut"), {actionId(), QVariant::fromValue(keys), setPresent | noAutoloading}), this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this, [this](QDBusPendingCallWatcher *w) {
        w->deleteLater();
        refresh();
    });
}
