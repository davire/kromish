#pragma once

#include <QObject>
#include <QStringList>
#include <QtQml/qqmlregistration.h>

// Links the widgets of one plasmashell about the apps pinned to the shelf.
// The task bar owns the pins and publishes them; other widgets read them and ask for changes.
// Every instance shares the same state, so widgets need no reference to each other.
class ShelfPins : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    // Launcher URLs pinned in the current activity, e.g. "applications:org.kde.dolphin.desktop"
    Q_PROPERTY(QStringList launchers READ launchers NOTIFY launchersChanged)

public:
    explicit ShelfPins(QObject *parent = nullptr);
    ~ShelfPins() override;

    QStringList launchers() const;

    Q_INVOKABLE void publish(const QStringList &launchers);
    Q_INVOKABLE void requestPin(const QString &launcherUrl, bool pinned);

signals:
    void launchersChanged();
    void pinRequested(const QString &launcherUrl, bool pinned);
};
