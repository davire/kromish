#include "panelclickwatcher.h"

#include <QCoreApplication>
#include <QEvent>
#include <QGlobalStatic>
#include <QList>
#include <QMouseEvent>
#include <QQuickWindow>
#include <QWindow>

namespace {

class PanelFilter : public QObject
{
public:
    QList<PanelClickWatcher *> watchers;
    bool installed = false;

    void ensureInstalled()
    {
        if (installed || !QCoreApplication::instance()) return;
        QCoreApplication::instance()->installEventFilter(this);
        installed = true;
    }

protected:
    bool eventFilter(QObject *watched, QEvent *event) override
    {
        if (event->type() != QEvent::MouseButtonPress || watchers.isEmpty()) {
            return false;
        }
        auto *win = qobject_cast<QWindow *>(watched);
        if (!win) return false;
        auto *me = static_cast<QMouseEvent *>(event);

        const auto list = watchers;
        for (PanelClickWatcher *w : list) {
            if (!w || !w->active() || !w->target()) continue;
            QQuickWindow *panelWin = w->target()->window();
            if (win != panelWin) continue;
            const QPointF local = w->target()->mapFromScene(me->position());
            if (!w->target()->contains(local)) {
                emit w->clickedOutside();
            }
        }
        return false;
    }
};

Q_GLOBAL_STATIC(PanelFilter, sharedFilter)

} // namespace

PanelClickWatcher::PanelClickWatcher(QObject *parent)
    : QObject(parent)
{
    sharedFilter->ensureInstalled();
    sharedFilter->watchers.append(this);
}

PanelClickWatcher::~PanelClickWatcher()
{
    if (!sharedFilter.isDestroyed()) {
        sharedFilter->watchers.removeOne(this);
    }
}

void PanelClickWatcher::setTarget(QQuickItem *target)
{
    if (m_target == target) return;
    m_target = target;
    emit targetChanged();
}

void PanelClickWatcher::setActive(bool active)
{
    if (m_active == active) return;
    m_active = active;
    emit activeChanged();
}
