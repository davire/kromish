#pragma once

#include <QObject>
#include <QVariantList>
#include <QtQml/qqmlregistration.h>

// Provides keyboard-map tool detection, clipboard copy, and lazy background-loaded
// emoji & Unicode character search for InputMethodsView.
class InputHelper : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(bool hasKeymapTool READ hasKeymapTool CONSTANT)
    Q_PROPERTY(bool ready READ ready NOTIFY readyChanged)

public:
    explicit InputHelper(QObject *parent = nullptr);

    bool hasKeymapTool() const;
    bool ready() const;

    Q_INVOKABLE void ensureLoaded();
    Q_INVOKABLE QVariantList searchChars(const QString &query, int limit = 36) const;
    Q_INVOKABLE void copyText(const QString &text) const;

signals:
    void readyChanged();
};
