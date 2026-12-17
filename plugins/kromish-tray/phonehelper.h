#pragma once

#include <QObject>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>

// Asynchronous D-Bus helper for KDE Connect (phone connectivity status & sending text/clipboard).
class PhoneHelper : public QObject
{
    Q_OBJECT
    QML_ELEMENT

public:
    explicit PhoneHelper(QObject *parent = nullptr);

    // Starts an async refresh of connectivity_report for deviceId; emits connectivityUpdated when ready.
    Q_INVOKABLE void refreshConnectivity(const QString &deviceId);
    Q_INVOKABLE QString networkType(const QString &deviceId) const;
    Q_INVOKABLE int networkStrength(const QString &deviceId) const;
    Q_INVOKABLE QString networkIcon(const QString &deviceId) const;

    Q_INVOKABLE void sendText(const QString &deviceId, const QString &text);
    Q_INVOKABLE void sendTextToDefaultPhone(const QString &text);
    Q_INVOKABLE void sendClipboard(const QString &deviceId);

signals:
    void connectivityUpdated(const QString &deviceId);

private:
    struct ConnectivityInfo {
        QString type;
        int strength = -1;
        QString icon;
    };
    QHash<QString, ConnectivityInfo> m_connectivity;
    QSet<QString> m_subscribed;

    void ensureSubscribed(const QString &deviceId);

private slots:
    void onConnectivityRefreshed(const QString &type, int strength);
};
