#include "ciscovpn.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QProcess>
#include <QRegularExpression>
#include <QXmlStreamReader>

CiscoVpn::CiscoVpn(QObject *parent)
    : QObject(parent)
{
    // KROMISH_CISCO_DIR stands in for the client's folder, with its preferences inside: the tests
    // give a fake client there, so they never reach the real tunnel.
    const QString fake = qEnvironmentVariable("KROMISH_CISCO_DIR");
    const QStringList roots = fake.isEmpty() ? QStringList{QStringLiteral("/opt/cisco/secureclient"), QStringLiteral("/opt/cisco/anyconnect")}
                                             : QStringList{fake};
    for (const QString &root : roots) {
        const QFileInfo vpn(root + QStringLiteral("/bin/vpn"));
        if (vpn.isExecutable()) {
            m_bin = vpn.absolutePath();
            m_product = root.endsWith(QLatin1String("secureclient")) ? QStringLiteral("Cisco Secure Client") : QStringLiteral("Cisco AnyConnect");
            break;
        }
    }
    m_prefs = (fake.isEmpty() ? QDir::homePath() : fake) + QStringLiteral("/.anyconnect");
    readHost();
}

void CiscoVpn::readHost()
{
    QFile file(m_prefs);
    if (!file.open(QIODevice::ReadOnly)) return;
    QXmlStreamReader xml(&file);
    while (!xml.atEnd()) {
        if (xml.readNext() == QXmlStreamReader::StartElement && xml.name() == QLatin1String("DefaultHostName")) {
            m_host = xml.readElementText().trimmed();
            return;
        }
    }
}

void CiscoVpn::setState(const QString &state)
{
    if (state == m_state) return;
    m_state = state;
    emit changed();
}

void CiscoVpn::refresh()
{
    if (m_bin.isEmpty() || m_query) return;
    const QString host = m_host;
    readHost();
    if (host != m_host) emit changed();

    m_query = new QProcess(this);
    connect(m_query, &QProcess::finished, this, [this]() {
        static const QRegularExpression stateRe(QStringLiteral(">>\\s*state:\\s*(\\w+)"));
        const QString output = QString::fromUtf8(m_query->readAllStandardOutput());
        QString last;
        for (auto it = stateRe.globalMatch(output); it.hasNext();) last = it.next().captured(1).toLower();
        m_query->deleteLater();
        m_query = nullptr;
        if (last == QLatin1String("reconnecting")) last = QStringLiteral("connecting");
        if (last == QLatin1String("connected") || last == QLatin1String("disconnected") || last == QLatin1String("connecting")
            || last == QLatin1String("disconnecting")) {
            setState(last);
        } else {
            setState(QString());
        }
    });
    connect(m_query, &QProcess::errorOccurred, this, [this](QProcess::ProcessError error) {
        if (error != QProcess::FailedToStart) return;
        m_query->deleteLater();
        m_query = nullptr;
        setState(QString());
    });
    m_query->start(m_bin + QStringLiteral("/vpn"), {QStringLiteral("state")});
}

void CiscoVpn::openClient()
{
    if (m_bin.isEmpty()) return;
    QProcess::startDetached(m_bin + QStringLiteral("/vpnui"), {});
}

void CiscoVpn::disconnectTunnel()
{
    if (m_bin.isEmpty()) return;
    setState(QStringLiteral("disconnecting"));
    auto *proc = new QProcess(this);
    connect(proc, &QProcess::finished, this, [this, proc]() {
        proc->deleteLater();
        refresh();
    });
    connect(proc, &QProcess::errorOccurred, this, [this, proc](QProcess::ProcessError error) {
        if (error != QProcess::FailedToStart) return;
        proc->deleteLater();
        refresh();
    });
    proc->start(m_bin + QStringLiteral("/vpn"), {QStringLiteral("disconnect")});
}
