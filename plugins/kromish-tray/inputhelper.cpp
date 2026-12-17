#include "inputhelper.h"

#include <QClipboard>
#include <QFile>
#include <QGlobalStatic>
#include <QGuiApplication>
#include <QList>
#include <QPointer>
#include <QRegularExpression>
#include <QRunnable>
#include <QStandardPaths>
#include <QTextStream>
#include <QThreadPool>
#include <QVariantMap>

namespace {

struct CharEntry {
    QString ch;
    QString name;     // lowercase for matching
    QString dispName; // display name
    QString codeHex;  // uppercase hex, e.g. "1F680"
    bool isEmoji = false;
};

struct SharedCharDb {
    QList<CharEntry> entries;
    bool loaded = false;
    bool loading = false;
};

Q_GLOBAL_STATIC(SharedCharDb, charDb)

QString codePointsToString(const QStringList &hexParts)
{
    QString out;
    for (const QString &hex : hexParts) {
        bool ok = false;
        uint cp = hex.toUInt(&ok, 16);
        if (ok && cp > 0) out += QString::fromUcs4(reinterpret_cast<const char32_t *>(&cp), 1);
    }
    return out;
}

QList<CharEntry> loadFromDisk()
{
    QList<CharEntry> list;

    QFile emojiFile(QStringLiteral("/usr/share/unicode/emoji/emoji-test.txt"));
    if (emojiFile.open(QIODevice::ReadOnly | QIODevice::Text)) {
        QTextStream in(&emojiFile);
        while (!in.atEnd()) {
            const QString line = in.readLine();
            if (line.isEmpty() || line.startsWith(QLatin1Char('#'))) continue;
            const int semi = line.indexOf(QLatin1Char(';'));
            const int hash = line.indexOf(QLatin1Char('#'), semi + 1);
            if (semi < 0 || hash < 0) continue;
            if (line.mid(semi + 1, hash - semi - 1).trimmed() != QLatin1String("fully-qualified")) continue;

            const QStringList cps = line.left(semi).trimmed().split(QLatin1Char(' '), Qt::SkipEmptyParts);
            const QString afterHash = line.mid(hash + 1).trimmed();
            const int sp = afterHash.indexOf(QLatin1Char(' '));
            if (sp < 0) continue;

            const QString ch = afterHash.left(sp);
            QString name = afterHash.mid(sp + 1).trimmed();
            // Strip version prefix like "E15.0 "
            if (name.startsWith(QLatin1Char('E')) && name.indexOf(QLatin1Char(' ')) > 0) {
                name = name.mid(name.indexOf(QLatin1Char(' ')) + 1).trimmed();
            }
            list.append({ch, name.toLower(), name, cps.join(QLatin1Char(' ')).toUpper(), true});
        }
    }

    QFile uniFile(QStringLiteral("/usr/share/unicode/UnicodeData.txt"));
    if (uniFile.open(QIODevice::ReadOnly | QIODevice::Text)) {
        QTextStream in(&uniFile);
        while (!in.atEnd()) {
            const QString line = in.readLine();
            const QStringList cols = line.split(QLatin1Char(';'));
            if (cols.size() < 3) continue;
            const QString &hex = cols[0];
            const QString &name = cols[1];
            const QString &cat = cols[2];
            if (name.startsWith(QLatin1Char('<')) || cat == QLatin1String("Cc") || cat == QLatin1String("Cf")) continue;
            bool ok = false;
            uint cp = hex.toUInt(&ok, 16);
            if (!ok || cp < 0x00A0 || cp > 0x10FFFF) continue;
            if (cp >= 0xD800 && cp <= 0xDFFF) continue;
            const QString ch = codePointsToString({hex});
            if (!ch.isEmpty()) {
                list.append({ch, name.toLower(), name, hex.toUpper(), false});
            }
        }
    }

    return list;
}

} // namespace

InputHelper::InputHelper(QObject *parent)
    : QObject(parent)
{
}

bool InputHelper::hasKeymapTool() const
{
    return !QStandardPaths::findExecutable(QStringLiteral("tastenbrett")).isEmpty();
}

bool InputHelper::ready() const
{
    return charDb->loaded;
}

void InputHelper::ensureLoaded()
{
    if (charDb->loaded || charDb->loading) return;
    charDb->loading = true;
    QPointer<InputHelper> self(this);
    QThreadPool::globalInstance()->start([self]() {
        QList<CharEntry> loaded = loadFromDisk();
        QMetaObject::invokeMethod(qApp, [self, loaded = std::move(loaded)]() mutable {
            charDb->entries = std::move(loaded);
            charDb->loaded = true;
            charDb->loading = false;
            if (self) emit self->readyChanged();
        }, Qt::QueuedConnection);
    });
}

QVariantList InputHelper::searchChars(const QString &query, int limit) const
{
    const QString q = query.trimmed().toLower();
    if (q.isEmpty() || !charDb->loaded) return {};

    QString hexQuery = q;
    if (hexQuery.startsWith(QLatin1String("u+"))) hexQuery = hexQuery.mid(2);
    static const QRegularExpression hexRe(QStringLiteral("^[0-9a-f]{2,6}$"));
    const bool isHex = hexRe.match(hexQuery).hasMatch();
    const QString hexUpper = hexQuery.toUpper();

    QVariantList emojiMatches;
    QVariantList uniMatches;
    for (const CharEntry &e : std::as_const(charDb->entries)) {
        const bool match = (isHex && e.codeHex.startsWith(hexUpper)) || e.name.contains(q);
        if (!match) continue;
        QVariantMap item;
        item[QStringLiteral("ch")] = e.ch;
        item[QStringLiteral("name")] = e.dispName;
        item[QStringLiteral("code")] = QStringLiteral("U+") + e.codeHex;
        if (e.isEmoji) {
            if (emojiMatches.size() < limit) emojiMatches.append(item);
        } else {
            if (uniMatches.size() < limit) uniMatches.append(item);
        }
        if (emojiMatches.size() >= limit && uniMatches.size() >= limit) break;
    }

    QVariantList out = emojiMatches;
    for (const QVariant &v : std::as_const(uniMatches)) {
        if (out.size() >= limit) break;
        out.append(v);
    }
    return out;
}

void InputHelper::copyText(const QString &text) const
{
    if (text.isEmpty()) return;
    if (auto *cb = QGuiApplication::clipboard()) {
        cb->setText(text);
    }
}
