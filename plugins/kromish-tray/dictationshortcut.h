// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QKeyCombination>
#include <QList>
#include <QObject>
#include <QString>
#include <QStringList>
#include <QtQml/qqmlregistration.h>

// Who holds Meta+D, the key of the dictation on ChromeOS (Search+D)?
//
// KDE gives it to "Peek at Desktop" by default, and Kromish takes no key from anybody: the dictation
// then answers to Alt+Shift+D only. The settings of the widget show who holds Meta+D and offer to
// move it to the dictation; nothing changes before the user asks.
class DictationShortcut : public QObject
{
    Q_OBJECT
    QML_ELEMENT

    // The dictation answers to Meta+D
    Q_PROPERTY(bool held READ held NOTIFY changed)
    // The other action that holds Meta+D, as System Settings names it ("KWin: Peek at Desktop");
    // empty when the key is free or ours
    Q_PROPERTY(QString holder READ holder NOTIFY changed)
    // False until the shortcut service has answered: nothing is offered on a guess
    Q_PROPERTY(bool known READ known NOTIFY changed)

public:
    explicit DictationShortcut(QObject *parent = nullptr);

    bool held() const { return m_held; }
    QString holder() const { return m_holderId.size() == 4 ? m_holderId.at(2) + QStringLiteral(": ") + m_holderId.at(3) : QString(); }
    bool known() const { return m_known; }

    Q_INVOKABLE void refresh();
    // Takes Meta+D away from its holder, which keeps its other keys, and gives it to the dictation
    Q_INVOKABLE void claim();

    static QStringList actionId()
    {
        return {QStringLiteral("kromish_dictation"), QStringLiteral("toggle"), QStringLiteral("Kromish Dictation"),
                QStringLiteral("Start or stop the dictation")};
    }
    static int preferredKey() { return QKeyCombination(Qt::MetaModifier, Qt::Key_D).toCombined(); }
    static int fallbackKey() { return QKeyCombination(Qt::AltModifier | Qt::ShiftModifier, Qt::Key_D).toCombined(); }

signals:
    void changed();

private:
    void give();

    bool m_held = false;
    bool m_known = false;
    QStringList m_holderId;
};
