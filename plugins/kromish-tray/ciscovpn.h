#pragma once

#include <QObject>
#include <QString>
#include <QtQml/qqmlregistration.h>

class QProcess;

// Cisco Secure Client / AnyConnect, which runs its own tunnel outside NetworkManager.
// The state comes from its command-line client, read off the interface thread. Connecting opens
// Cisco's own window, which asks for the password itself: Kromish never handles the credentials.
class CiscoVpn : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(bool available READ available NOTIFY changed)
    Q_PROPERTY(QString product READ product NOTIFY changed)
    Q_PROPERTY(QString host READ host NOTIFY changed)
    // "connected", "disconnected", "connecting", "disconnecting" or "" while unknown
    Q_PROPERTY(QString state READ state NOTIFY changed)

public:
    explicit CiscoVpn(QObject *parent = nullptr);

    bool available() const { return !m_bin.isEmpty(); }
    QString product() const { return m_product; }
    QString host() const { return m_host; }
    QString state() const { return m_state; }

    Q_INVOKABLE void refresh();
    Q_INVOKABLE void openClient();
    Q_INVOKABLE void disconnectTunnel();

signals:
    void changed();

private:
    void readHost();
    void setState(const QString &state);

    QString m_bin;     // folder of the client's programs, empty without a client
    QString m_prefs;   // the user's preferences, which keep the last server
    QString m_product;
    QString m_host;
    QString m_state;
    QProcess *m_query = nullptr;
};
