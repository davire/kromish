#include "shelfpins.h"

#include <QGlobalStatic>
#include <QList>

namespace {

struct SharedPins {
    QStringList launchers;
    QList<ShelfPins *> instances;
};

Q_GLOBAL_STATIC(SharedPins, shared)

} // namespace

ShelfPins::ShelfPins(QObject *parent)
    : QObject(parent)
{
    shared->instances.append(this);
}

ShelfPins::~ShelfPins()
{
    if (!shared.isDestroyed()) shared->instances.removeOne(this);
}

QStringList ShelfPins::launchers() const
{
    return shared->launchers;
}

void ShelfPins::publish(const QStringList &launchers)
{
    if (shared->launchers == launchers) return;
    shared->launchers = launchers;
    const auto instances = shared->instances;
    for (ShelfPins *pins : instances) emit pins->launchersChanged();
}

void ShelfPins::requestPin(const QString &launcherUrl, bool pinned)
{
    if (launcherUrl.isEmpty()) return;
    const auto instances = shared->instances;
    for (ShelfPins *pins : instances) emit pins->pinRequested(launcherUrl, pinned);
}
