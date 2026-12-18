#pragma once

#include <QObject>
#include <QStringList>
#include <QVariantList>
#include <QtQml/qqmlregistration.h>

// The temporary dimming KWin applies on top of each screen's brightness, as when an idle screen is
// dimmed by the power management. It has no D-Bus API: kscreen-doctor reads it, and accepts the
// undocumented setting output.<name>.dimming.<0-100>. Every call is asynchronous.
class ScreenDimming : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    // [{ name, dimming (percent), panel (built-in screen), model (from the EDID, may be empty) }]
    Q_PROPERTY(QVariantList outputs READ outputs NOTIFY outputsChanged)
    // False when kscreen-doctor is missing
    Q_PROPERTY(bool available READ available CONSTANT)

public:
    explicit ScreenDimming(QObject *parent = nullptr);

    QVariantList outputs() const { return m_outputs; }
    bool available() const;

    Q_INVOKABLE void refresh();
    // Back to full brightness; every screen when no name is given
    Q_INVOKABLE void restore(const QStringList &names = {});

    // For the tests: reads the output of "kscreen-doctor -o"
    static QVariantList parse(const QString &listing);

signals:
    void outputsChanged();

private:
    void run(const QStringList &arguments, bool listing);

    QVariantList m_outputs;
    bool m_listing = false;
};
