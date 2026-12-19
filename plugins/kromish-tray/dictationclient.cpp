#include "dictationclient.h"

#include <QDesktopServices>
#include <QDir>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLocalSocket>
#include <QProcess>
#include <QStandardPaths>
#include <QTimer>
#include <QUrl>

#include <unistd.h>

DictationClient::DictationClient(QObject *parent)
    : QObject(parent)
    , m_socketPath(defaultSocketPath())
    , m_socket(new QLocalSocket(this))
    , m_reconnectTimer(new QTimer(this))
{
    m_reconnectTimer->setSingleShot(true);
    m_reconnectTimer->setInterval(2500);
    connect(m_reconnectTimer, &QTimer::timeout, this, &DictationClient::connectToDaemon);

    connect(m_socket, &QLocalSocket::connected, this, [this]() {
        m_connected = true;
        m_reconnectTimer->stop();
        m_buffer.clear();
        emit stateChanged();
        sendCommand(QStringLiteral("status"));
    });

    connect(m_socket, &QLocalSocket::disconnected, this, [this]() {
        m_connected = false;
        m_daemonState = QStringLiteral("offline");
        m_micLevel = 0.0;
        emit levelChanged();
        emit stateChanged();
        scheduleReconnect();
    });

    connect(m_socket, &QLocalSocket::errorOccurred, this, [this](QLocalSocket::LocalSocketError) {
        if (!m_connected) {
            scheduleReconnect();
        }
    });

    connect(m_socket, &QLocalSocket::readyRead, this, [this]() {
        m_buffer.append(m_socket->readAll());
        while (true) {
            const int nl = m_buffer.indexOf('\n');
            if (nl < 0)
                break;
            const QByteArray line = m_buffer.left(nl).trimmed();
            m_buffer.remove(0, nl + 1);
            if (line.isEmpty())
                continue;
            QJsonParseError err{};
            const QJsonDocument doc = QJsonDocument::fromJson(line, &err);
            if (err.error == QJsonParseError::NoError && doc.isObject()) {
                handleMessage(doc.object());
            }
        }
    });

    connectToDaemon();
}

DictationClient::~DictationClient()
{
    if (m_reconnectTimer)
        m_reconnectTimer->stop();
    if (m_socket && m_socket->state() != QLocalSocket::UnconnectedState)
        m_socket->disconnectFromServer();
}

QString DictationClient::defaultSocketPath()
{
    const QString runtimeDir = qEnvironmentVariable("XDG_RUNTIME_DIR");
    if (!runtimeDir.isEmpty() && QDir(runtimeDir).exists())
        return QDir(runtimeDir).filePath(QStringLiteral("kromish-dictation.sock"));
    return QStringLiteral("/tmp/kromish-dictation-%1.sock").arg(static_cast<qulonglong>(::getuid()));
}

QString DictationClient::findDaemonExecutable()
{
    const QString dataHome = QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation);
    const QString installed = dataHome + QStringLiteral("/kromish/dictation/kromish-dictationd");
    if (QFileInfo::exists(installed) && QFileInfo(installed).isExecutable())
        return installed;
    const QString inPath = QStandardPaths::findExecutable(QStringLiteral("kromish-dictationd"));
    if (!inPath.isEmpty())
        return inPath;
    return {};
}

void DictationClient::connectToDaemon()
{
    if (m_socket->state() == QLocalSocket::ConnectedState
        || m_socket->state() == QLocalSocket::ConnectingState) {
        return;
    }
    m_socket->connectToServer(m_socketPath);
}

void DictationClient::scheduleReconnect()
{
    if (!m_reconnectTimer->isActive())
        m_reconnectTimer->start();
}

void DictationClient::startDaemon()
{
    if (m_connected)
        return;
    const QString exe = findDaemonExecutable();
    if (exe.isEmpty()) {
        m_errorMessage = QStringLiteral("kromish-dictationd not found");
        emit stateChanged();
        return;
    }
    QProcess::startDetached(exe, {});
    QTimer::singleShot(450, this, &DictationClient::connectToDaemon);
}

void DictationClient::restartDaemon()
{
    if (!m_connected) {
        startDaemon();
        return;
    }
    sendCommand(QStringLiteral("shutdown"));
    m_socket->flush();
    QTimer::singleShot(600, this, [this]() {
        m_connected = false;
        if (m_socket->state() != QLocalSocket::UnconnectedState)
            m_socket->abort();
        startDaemon();
    });
}

void DictationClient::sendCommand(const QString &cmd, const QJsonObject &extra)
{
    if (!m_connected) {
        connectToDaemon();
        return;
    }
    QJsonObject obj = extra;
    obj.insert(QStringLiteral("id"), m_nextId++);
    obj.insert(QStringLiteral("cmd"), cmd);
    const QByteArray payload = QJsonDocument(obj).toJson(QJsonDocument::Compact) + '\n';
    m_socket->write(payload);
}

void DictationClient::toggle()
{
    if (!m_connected) {
        startDaemon();
        return;
    }
    sendCommand(QStringLiteral("toggle"));
}

void DictationClient::start()
{
    sendCommand(QStringLiteral("start"));
}

void DictationClient::stop()
{
    sendCommand(QStringLiteral("stop"));
}

void DictationClient::setLanguage(const QString &language)
{
    QJsonObject extra;
    extra.insert(QStringLiteral("language"), language);
    sendCommand(QStringLiteral("set_language"), extra);
}

void DictationClient::setTierMode(const QString &mode)
{
    QJsonObject extra;
    extra.insert(QStringLiteral("tier_mode"), mode);
    sendCommand(QStringLiteral("set_tier"), extra);
}

void DictationClient::setEngine(const QString &engineId)
{
    QJsonObject extra;
    extra.insert(QStringLiteral("engine_id"), engineId);
    sendCommand(QStringLiteral("set_engine"), extra);
}

void DictationClient::setAutoInject(bool enabled)
{
    QJsonObject extra;
    extra.insert(QStringLiteral("enabled"), enabled);
    sendCommand(QStringLiteral("set_auto_inject"), extra);
}

void DictationClient::setCorrectSentences(bool enabled)
{
    QJsonObject extra;
    extra.insert(QStringLiteral("enabled"), enabled);
    sendCommand(QStringLiteral("set_correct_sentences"), extra);
}

void DictationClient::installCorrector()
{
    sendCommand(QStringLiteral("install_corrector"));
}

void DictationClient::prepare()
{
    sendCommand(QStringLiteral("prepare"));
}

void DictationClient::saveGlossary(const QStringList &terms, const QVariantMap &replacements)
{
    QJsonArray termsArr;
    for (const QString &t : terms)
        termsArr.append(t);
    QJsonObject replObj;
    for (auto it = replacements.constBegin(); it != replacements.constEnd(); ++it)
        replObj.insert(it.key(), it.value().toString());
    QJsonObject extra;
    extra.insert(QStringLiteral("terms"), termsArr);
    extra.insert(QStringLiteral("replacements"), replObj);
    sendCommand(QStringLiteral("set_glossary"), extra);
}

void DictationClient::reloadHardware()
{
    sendCommand(QStringLiteral("reload_hardware"));
}

void DictationClient::installEngine(const QString &engineId)
{
    QJsonObject extra;
    if (!engineId.isEmpty())
        extra.insert(QStringLiteral("engine_id"), engineId);
    sendCommand(QStringLiteral("install_engine"), extra);
}

void DictationClient::openGlossaryFile()
{
    if (!m_glossaryPath.isEmpty())
        QDesktopServices::openUrl(QUrl::fromLocalFile(m_glossaryPath));
}

void DictationClient::handleMessage(const QJsonObject &obj)
{
    const QString event = obj.value(QStringLiteral("event")).toString();
    if (event == QStringLiteral("level")) {
        const qreal rms = obj.value(QStringLiteral("rms")).toDouble(0.0);
        if (!qFuzzyCompare(rms, m_micLevel)) {
            m_micLevel = rms;
            emit levelChanged();
        }
        return;
    }
    if (event == QStringLiteral("state")) {
        m_daemonState = obj.value(QStringLiteral("state")).toString(m_daemonState);
        m_errorMessage = obj.value(QStringLiteral("error")).toString();
        if (m_daemonState != QLatin1String("recording") && !m_partialTranscript.isEmpty()) {
            m_partialTranscript.clear();
            emit transcriptChanged();
        }
        emit stateChanged();
        return;
    }
    if (event == QStringLiteral("partial")) {
        const QString partial = obj.value(QStringLiteral("text")).toString();
        if (partial != m_partialTranscript) {
            m_partialTranscript = partial;
            emit transcriptChanged();
        }
        return;
    }
    if (event == QStringLiteral("install_progress")) {
        m_installing = true;
        m_installProgress = obj.value(QStringLiteral("progress")).toInt(m_installProgress);
        m_installMessage = obj.value(QStringLiteral("message")).toString(m_installMessage);
        emit installChanged();
        return;
    }
    if (event == QStringLiteral("error")) {
        m_errorMessage = obj.value(QStringLiteral("message")).toString();
        emit stateChanged();
        return;
    }
    if (event == QStringLiteral("transcript")) {
        m_lastRawTranscript = obj.value(QStringLiteral("raw")).toString();
        m_lastTranscript = obj.value(QStringLiteral("text")).toString();
        m_lastInjectedVia = obj.value(QStringLiteral("injected_via")).toString();
        m_partialTranscript.clear(); // those words are final now
        emit transcriptChanged();
        return;
    }
    if (event == QStringLiteral("status") || obj.contains(QStringLiteral("hardware"))) {
        applyStatus(obj);
        return;
    }
    if (obj.contains(QStringLiteral("ok")) && !obj.value(QStringLiteral("ok")).toBool()) {
        m_errorMessage = obj.value(QStringLiteral("error")).toString();
        emit stateChanged();
    }
}

void DictationClient::applyStatus(const QJsonObject &obj)
{
    m_daemonState = obj.value(QStringLiteral("state")).toString(QStringLiteral("idle"));
    m_errorMessage = obj.value(QStringLiteral("error")).toString();
    m_language = obj.value(QStringLiteral("language")).toString(m_language);
    m_tierMode = obj.value(QStringLiteral("tier_mode")).toString(m_tierMode);
    m_effectiveTier = obj.value(QStringLiteral("effective_tier")).toInt(m_effectiveTier);
    m_autoInject = obj.value(QStringLiteral("auto_inject")).toBool(m_autoInject);
    m_correctSentences = obj.value(QStringLiteral("correct_sentences")).toBool(m_correctSentences);
    m_correctorInstalled = obj.value(QStringLiteral("corrector_installed")).toBool(m_correctorInstalled);
    if (obj.contains(QStringLiteral("corrector_device")))
        m_correctorDevice = obj.value(QStringLiteral("corrector_device")).toString();

    const QString newRaw = obj.value(QStringLiteral("last_raw")).toString();
    const QString newText = obj.value(QStringLiteral("last_text")).toString();
    const QString newVia = obj.value(QStringLiteral("last_injected_via")).toString();
    if (newRaw != m_lastRawTranscript || newText != m_lastTranscript || newVia != m_lastInjectedVia) {
        m_lastRawTranscript = newRaw;
        m_lastTranscript = newText;
        m_lastInjectedVia = newVia;
        emit transcriptChanged();
    }

    const QJsonObject hw = obj.value(QStringLiteral("hardware")).toObject();
    if (!hw.isEmpty()) {
        m_hardwareTier = hw.value(QStringLiteral("hardware_tier")).toInt(m_hardwareTier);
        m_tierReason = hw.value(QStringLiteral("tier_reason")).toString();
        m_captureBackend = hw.value(QStringLiteral("capture_backend")).toString();
        m_injectionBackend = hw.value(QStringLiteral("injection_backend")).toString();
        const QJsonObject gpu = hw.value(QStringLiteral("gpu")).toObject();
        m_gpuName = gpu.value(QStringLiteral("name")).toString();
        m_gpuVramMb = gpu.value(QStringLiteral("vram_mb")).toInt(0);
        m_cudaStatus = gpu.value(QStringLiteral("cuda_status")).toString();
        m_cudaDetail = gpu.value(QStringLiteral("cuda_detail")).toString();
    }

    const bool newInstalling = obj.value(QStringLiteral("installing")).toBool(false);
    const int newInstallProgress = obj.value(QStringLiteral("install_progress")).toInt(0);
    const QString newInstallMessage = obj.value(QStringLiteral("install_message")).toString();
    if (newInstalling != m_installing || newInstallProgress != m_installProgress || newInstallMessage != m_installMessage) {
        m_installing = newInstalling;
        m_installProgress = newInstallProgress;
        m_installMessage = newInstallMessage;
        emit installChanged();
    }

    const QJsonObject engine = obj.value(QStringLiteral("engine")).toObject();
    if (!engine.isEmpty()) {
        m_engineId = engine.value(QStringLiteral("id")).toString();
        m_engineName = engine.value(QStringLiteral("name")).toString();
        m_engineAvailable = engine.value(QStringLiteral("available")).toBool(false);
        m_engineHint = engine.value(QStringLiteral("hint")).toString();
        m_engineCanInstall = engine.value(QStringLiteral("can_auto_install")).toBool(false);
        m_engineInstallSize = engine.value(QStringLiteral("install_size_hint")).toString();
    }

    if (obj.contains(QStringLiteral("engines"))) {
        m_engines = obj.value(QStringLiteral("engines")).toArray().toVariantList();
    }

    const QJsonObject glossary = obj.value(QStringLiteral("glossary")).toObject();
    if (!glossary.isEmpty()) {
        m_glossaryPath = glossary.value(QStringLiteral("path")).toString();
        QStringList terms;
        const QJsonArray termsArr = glossary.value(QStringLiteral("terms")).toArray();
        for (const QJsonValue &v : termsArr)
            terms.append(v.toString());
        m_glossaryTerms = terms;
        m_glossaryReplacements = glossary.value(QStringLiteral("replacements")).toObject().toVariantMap();
        emit glossaryChanged();
    }

    emit stateChanged();
}
