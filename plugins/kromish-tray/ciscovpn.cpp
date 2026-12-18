#include "ciscovpn.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QProcess>
#include <QXmlStreamReader>

CiscoVpn::CiscoVpn(QObject *parent)
    : QObject(parent)
{
    // KROMISH_CISCO_DIR stands in for the client's folder, with its preferences and its network
    // interfaces inside: the tests give a fake client there, so they never reach the real tunnel.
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
    m_net = fake.isEmpty() ? QStringLiteral("/sys/class/net") : fake + QStringLiteral("/net");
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

// The tunnel is up when Cisco's interface (cscotun0) is. Read from the kernel, it costs a few small
// files: asking Cisco's command-line client would write some twenty lines to the journal each time.
void CiscoVpn::refresh()
{
    if (m_bin.isEmpty() || m_disconnecting) return;
    const QString host = m_host;
    readHost();
    if (host != m_host) emit changed();

    bool up = false;
    const QDir net(m_net);
    for (const QString &name : net.entryList({QStringLiteral("cscotun*")}, QDir::Dirs | QDir::NoDotAndDotDot)) {
        QFile flags(net.filePath(name + QStringLiteral("/flags")));
        if (flags.open(QIODevice::ReadOnly) && (flags.readAll().trimmed().toUInt(nullptr, 16) & 0x1)) up = true; // IFF_UP
    }
    setState(up ? QStringLiteral("connected") : QStringLiteral("disconnected"));
}

void CiscoVpn::openClient()
{
    if (m_bin.isEmpty()) return;
    QProcess::startDetached(m_bin + QStringLiteral("/vpnui"), {});
}

void CiscoVpn::disconnectTunnel()
{
    if (m_bin.isEmpty()) return;
    if (m_disconnecting) return;
    m_disconnecting = true;
    setState(QStringLiteral("disconnecting"));
    auto *proc = new QProcess(this);
    auto done = [this, proc]() {
        proc->deleteLater();
        m_disconnecting = false;
        refresh();
    };
    connect(proc, &QProcess::finished, this, done);
    connect(proc, &QProcess::errorOccurred, this, [done](QProcess::ProcessError error) {
        if (error == QProcess::FailedToStart) done();
    });
    proc->start(m_bin + QStringLiteral("/vpn"), {QStringLiteral("disconnect")});
}
