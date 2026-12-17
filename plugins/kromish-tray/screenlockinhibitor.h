#pragma once

#include <QObject>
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
    void setActive(bool active);

signals:
    void activeChanged();

private:
    ScreenLockInhibitor();
    void apply(bool active);

    bool m_active = false;
    uint m_screenSaverCookie = 0;
    uint m_powerCookie = 0;
};
