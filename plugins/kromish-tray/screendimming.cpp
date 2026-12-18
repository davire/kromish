#include "screendimming.h"

#include <QDir>
#include <QFile>
#include <QProcess>
#include <QRegularExpression>
#include <QStandardPaths>

namespace {

const QString tool = QStringLiteral("kscreen-doctor");

// Monitor name from the EDID display descriptors (tag 0xFC), empty if absent
QString edidModel(const QString &output)
{
    const QStringList cards = QDir(QStringLiteral("/sys/class/drm")).entryList({QStringLiteral("card*-") + output});
    for (const QString &card : cards) {
        QFile file(QStringLiteral("/sys/class/drm/%1/edid").arg(card));
        if (!file.open(QIODevice::ReadOnly)) continue;
        const QByteArray edid = file.readAll();
        // Four 18-byte descriptors from byte 54; a name one starts with 00 00 00 FC 00
        for (int descriptor = 54; descriptor + 18 <= qMin<qsizetype>(edid.size(), 126); descriptor += 18) {
            if (edid.mid(descriptor, 4) == QByteArray("\x00\x00\x00\xfc", 4)) {
                return QString::fromLatin1(edid.mid(descriptor + 5, 13)).section(QLatin1Char('\n'), 0, 0).trimmed();
            }
        }
    }
    return {};
}

} // namespace

ScreenDimming::ScreenDimming(QObject *parent)
    : QObject(parent)
{
}

bool ScreenDimming::available() const
{
    return !QStandardPaths::findExecutable(tool).isEmpty();
}

QVariantList ScreenDimming::parse(const QString &listing)
{
    static const QRegularExpression colours(QStringLiteral("\x1b\\[[0-9;]*m"));
    static const QRegularExpression dimmingRe(QStringLiteral("dimming to (\\d+)%"));
    QVariantList outputs;
    QString name;
    bool enabled = false;
    bool panel = false;
    int dimming = -1;
    const auto flush = [&]() {
        if (!name.isEmpty() && enabled && dimming >= 0) {
            outputs.append(QVariantMap{{QStringLiteral("name"), name},
                                       {QStringLiteral("dimming"), dimming},
                                       {QStringLiteral("panel"), panel},
                                       {QStringLiteral("model"), edidModel(name)}});
        }
    };
    for (const QString &raw : QString(listing).remove(colours).split(QLatin1Char('\n'))) {
        if (raw.startsWith(QLatin1String("Output:"))) {
            flush();
            name = raw.section(QLatin1Char(' '), 2, 2);
            enabled = panel = false;
            dimming = -1;
        } else if (raw.trimmed() == QLatin1String("enabled")) {
            enabled = true;
        } else if (raw.trimmed() == QLatin1String("Panel")) {
            panel = true;
        } else if (const auto match = dimmingRe.match(raw); match.hasMatch()) {
            dimming = match.captured(1).toInt();
        }
    }
    flush();
    return outputs;
}

void ScreenDimming::refresh()
{
    if (m_listing || !available()) return;
    run({QStringLiteral("-o")}, true);
}

void ScreenDimming::restore(const QStringList &names)
{
    QStringList arguments;
    if (names.isEmpty()) {
        for (const QVariant &output : std::as_const(m_outputs)) {
            arguments << QStringLiteral("output.%1.dimming.100").arg(output.toMap().value(QStringLiteral("name")).toString());
        }
    } else {
        for (const QString &name : names) arguments << QStringLiteral("output.%1.dimming.100").arg(name);
    }
    if (!arguments.isEmpty()) run(arguments, false);
}

void ScreenDimming::run(const QStringList &arguments, bool listing)
{
    auto *process = new QProcess(this);
    if (listing) m_listing = true;
    connect(process, &QProcess::finished, this, [this, process, listing]() {
        process->deleteLater();
        if (!listing) {
            refresh(); // show the result
            return;
        }
        m_listing = false;
        const QVariantList outputs = parse(QString::fromUtf8(process->readAllStandardOutput()));
        if (outputs != m_outputs) {
            m_outputs = outputs;
            emit outputsChanged();
        }
    });
    connect(process, &QProcess::errorOccurred, this, [this, process, listing](QProcess::ProcessError error) {
        if (error != QProcess::FailedToStart) return;
        process->deleteLater();
        if (listing) m_listing = false;
    });
    process->start(tool, arguments);
}
