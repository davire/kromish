#pragma once

#include <QDateTime>
#include <QObject>
#include <QTimer>
#include <memory>

// Keeps the screen on and unlocked while active, and remembers the choice across restarts.
// Shared by every TrayModel of the process: several holders would each take their own inhibition,
// and releasing one would leave the screen unable to lock.
class ScreenLockInhibitor : public QObject
{
    Q_OBJECT

public:
    static std::shared_ptr<ScreenLockInhibitor> shared();
    ~ScreenLockInhibitor() override;

    bool isActive() const { return m_active; }
    // End of the inhibition; invalid when it has none
    QDateTime until() const { return m_until; }
    void setActive(bool active, const QDateTime &until = {});

signals:
    void activeChanged();

private:
    ScreenLockInhibitor();
    void apply(bool active);
    void checkEnd();

    bool m_active = false;
    QDateTime m_until;
    QTimer m_endTimer;
    uint m_screenSaverCookie = 0;
    uint m_powerCookie = 0;
};
