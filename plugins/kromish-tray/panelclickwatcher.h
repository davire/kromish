#pragma once

#include <QObject>
#include <QPointer>
#include <QQuickItem>
#include <QtQml/qqmlregistration.h>

// Notifies a panel widget when the user presses a mouse button elsewhere on the same panel window.
// Plasma's panel does not steal focus on Wayland, so clicking the panel would otherwise leave
// PlasmoidItem popups open.
class PanelClickWatcher : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(QQuickItem *target READ target WRITE setTarget NOTIFY targetChanged)
    Q_PROPERTY(bool active READ active WRITE setActive NOTIFY activeChanged)

public:
    explicit PanelClickWatcher(QObject *parent = nullptr);
    ~PanelClickWatcher() override;

    QQuickItem *target() const { return m_target; }
    void setTarget(QQuickItem *target);

    bool active() const { return m_active; }
    void setActive(bool active);

signals:
    void targetChanged();
    void activeChanged();
    void clickedOutside();

private:
    QPointer<QQuickItem> m_target;
    bool m_active = false;
};
