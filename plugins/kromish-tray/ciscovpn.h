#pragma once

#include <QObject>
#include <QString>
#include <QtQml/qqmlregistration.h>

// Cisco Secure Client / AnyConnect, which runs its own tunnel outside NetworkManager.
// The state is that of its network interface. Connecting opens Cisco's own window, which asks for
// the password itself: Kromish never handles the credentials. Disconnecting asks its command-line client.
class CiscoVpn : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(bool available READ available NOTIFY changed)
    Q_PROPERTY(QString product READ product NOTIFY changed)
    Q_PROPERTY(QString host READ host NOTIFY changed)
    // "connected", "disconnected", or "disconnecting" while Kromish stops the tunnel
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
    QString m_net;     // the kernel's network interfaces
    QString m_product;
    QString m_host;
    QString m_state;
    bool m_disconnecting = false;
};
