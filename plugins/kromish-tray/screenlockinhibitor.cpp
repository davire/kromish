#include "screenlockinhibitor.h"

#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusReply>
#include <QSettings>
#include <QStandardPaths>

namespace {

struct Service {
    QString name;
    QString path;
    QString interface;
};

const Service screenSaver{QStringLiteral("org.freedesktop.ScreenSaver"), QStringLiteral("/ScreenSaver"),
                          QStringLiteral("org.freedesktop.ScreenSaver")};
const Service powerManagement{QStringLiteral("org.freedesktop.PowerManagement.Inhibit"),
                              QStringLiteral("/org/freedesktop/PowerManagement/Inhibit"),
                              QStringLiteral("org.freedesktop.PowerManagement.Inhibit")};

uint inhibit(const Service &service, const QString &reason)
{
    QDBusMessage msg = QDBusMessage::createMethodCall(service.name, service.path, service.interface, QStringLiteral("Inhibit"));
    msg << QStringLiteral("Kromish") << reason;
    const QDBusReply<uint> reply = QDBusConnection::sessionBus().call(msg);
    return reply.isValid() ? reply.value() : 0;
}

void release(const Service &service, uint &cookie)
{
    if (cookie == 0) return;
    QDBusMessage msg = QDBusMessage::createMethodCall(service.name, service.path, service.interface, QStringLiteral("UnInhibit"));
    msg << cookie;
    QDBusConnection::sessionBus().asyncCall(msg);
    cookie = 0;
}

QString settingsPath()
{
    return QStandardPaths::writableLocation(QStandardPaths::ConfigLocation) + QStringLiteral("/kromish-statusarea.conf");
}

const QString activeKey = QStringLiteral("ScreenLockInhibited");

} // namespace

std::shared_ptr<ScreenLockInhibitor> ScreenLockInhibitor::shared()
{
    static std::weak_ptr<ScreenLockInhibitor> instance;
    auto inhibitor = instance.lock();
    if (!inhibitor) {
        inhibitor.reset(new ScreenLockInhibitor);
        instance = inhibitor;
    }
    return inhibitor;
}

ScreenLockInhibitor::ScreenLockInhibitor()
{
    const QSettings settings(settingsPath(), QSettings::IniFormat);
    if (settings.value(activeKey, false).toBool()) apply(true);
}

ScreenLockInhibitor::~ScreenLockInhibitor()
{
    apply(false);
}

void ScreenLockInhibitor::setActive(bool active)
{
    QSettings settings(settingsPath(), QSettings::IniFormat);
    settings.setValue(activeKey, active);
    if (m_active == active) return;
    apply(active);
    emit activeChanged();
}

void ScreenLockInhibitor::apply(bool active)
{
    if (m_active == active) return;
    m_active = active;
    if (active) {
        m_screenSaverCookie = inhibit(screenSaver, QStringLiteral("Verrouillage bloqué par l'utilisateur"));
        m_powerCookie = inhibit(powerManagement, QStringLiteral("Veille et verrouillage bloqués"));
    } else {
        release(screenSaver, m_screenSaverCookie);
        release(powerManagement, m_powerCookie);
    }
}
