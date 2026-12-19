#pragma once

#include <QJsonObject>
#include <QObject>
#include <QString>
#include <QStringList>
#include <QVariantList>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>

class QLocalSocket;
class QTimer;

// Non-blocking Unix-socket client for kromish-dictationd.
class DictationClient : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(bool connected READ connected NOTIFY stateChanged)
    Q_PROPERTY(QString daemonState READ daemonState NOTIFY stateChanged)
    Q_PROPERTY(QString errorMessage READ errorMessage NOTIFY stateChanged)
    Q_PROPERTY(QString language READ language NOTIFY stateChanged)
    Q_PROPERTY(QString tierMode READ tierMode NOTIFY stateChanged)
    Q_PROPERTY(int hardwareTier READ hardwareTier NOTIFY stateChanged)
    Q_PROPERTY(int effectiveTier READ effectiveTier NOTIFY stateChanged)
    Q_PROPERTY(QString tierReason READ tierReason NOTIFY stateChanged)
    Q_PROPERTY(QString gpuName READ gpuName NOTIFY stateChanged)
    Q_PROPERTY(int gpuVramMb READ gpuVramMb NOTIFY stateChanged)
    Q_PROPERTY(QString cudaStatus READ cudaStatus NOTIFY stateChanged)
    Q_PROPERTY(QString cudaDetail READ cudaDetail NOTIFY stateChanged)
    Q_PROPERTY(QString captureBackend READ captureBackend NOTIFY stateChanged)
    Q_PROPERTY(QString injectionBackend READ injectionBackend NOTIFY stateChanged)
    Q_PROPERTY(bool autoInject READ autoInject NOTIFY stateChanged)
    // The small model that corrects each sentence: wanted, installed, and where it runs ("" when not)
    Q_PROPERTY(bool correctSentences READ correctSentences NOTIFY stateChanged)
    Q_PROPERTY(bool correctorInstalled READ correctorInstalled NOTIFY stateChanged)
    Q_PROPERTY(QString correctorDevice READ correctorDevice NOTIFY stateChanged)
    Q_PROPERTY(QString engineId READ engineId NOTIFY stateChanged)
    Q_PROPERTY(QString engineName READ engineName NOTIFY stateChanged)
    Q_PROPERTY(bool engineAvailable READ engineAvailable NOTIFY stateChanged)
    Q_PROPERTY(QString engineHint READ engineHint NOTIFY stateChanged)
    Q_PROPERTY(bool engineCanInstall READ engineCanInstall NOTIFY stateChanged)
    Q_PROPERTY(QString engineInstallSize READ engineInstallSize NOTIFY stateChanged)
    Q_PROPERTY(bool installing READ installing NOTIFY installChanged)
    Q_PROPERTY(int installProgress READ installProgress NOTIFY installChanged)
    Q_PROPERTY(QString installMessage READ installMessage NOTIFY installChanged)
    Q_PROPERTY(QVariantList engines READ engines NOTIFY stateChanged)
    Q_PROPERTY(qreal micLevel READ micLevel NOTIFY levelChanged)
    Q_PROPERTY(QString lastRawTranscript READ lastRawTranscript NOTIFY transcriptChanged)
    Q_PROPERTY(QString lastTranscript READ lastTranscript NOTIFY transcriptChanged)
    Q_PROPERTY(QString lastInjectedVia READ lastInjectedVia NOTIFY transcriptChanged)
    // What the engine hears right now and may still change; empty once the words are final
    Q_PROPERTY(QString partialTranscript READ partialTranscript NOTIFY transcriptChanged)
    Q_PROPERTY(QString glossaryPath READ glossaryPath NOTIFY glossaryChanged)
    Q_PROPERTY(QStringList glossaryTerms READ glossaryTerms NOTIFY glossaryChanged)
    Q_PROPERTY(QVariantMap glossaryReplacements READ glossaryReplacements NOTIFY glossaryChanged)
    Q_PROPERTY(QString socketPath READ socketPath CONSTANT)

public:
    explicit DictationClient(QObject *parent = nullptr);
    ~DictationClient() override;

    bool connected() const { return m_connected; }
    QString daemonState() const { return m_daemonState; }
    QString errorMessage() const { return m_errorMessage; }
    QString language() const { return m_language; }
    QString tierMode() const { return m_tierMode; }
    int hardwareTier() const { return m_hardwareTier; }
    int effectiveTier() const { return m_effectiveTier; }
    QString tierReason() const { return m_tierReason; }
    QString gpuName() const { return m_gpuName; }
    int gpuVramMb() const { return m_gpuVramMb; }
    QString cudaStatus() const { return m_cudaStatus; }
    QString cudaDetail() const { return m_cudaDetail; }
    QString captureBackend() const { return m_captureBackend; }
    QString injectionBackend() const { return m_injectionBackend; }
    bool autoInject() const { return m_autoInject; }
    bool correctSentences() const { return m_correctSentences; }
    bool correctorInstalled() const { return m_correctorInstalled; }
    QString correctorDevice() const { return m_correctorDevice; }
    QString engineId() const { return m_engineId; }
    QString engineName() const { return m_engineName; }
    bool engineAvailable() const { return m_engineAvailable; }
    QString engineHint() const { return m_engineHint; }
    bool engineCanInstall() const { return m_engineCanInstall; }
    QString engineInstallSize() const { return m_engineInstallSize; }
    bool installing() const { return m_installing; }
    int installProgress() const { return m_installProgress; }
    QString installMessage() const { return m_installMessage; }
    QVariantList engines() const { return m_engines; }
    qreal micLevel() const { return m_micLevel; }
    QString lastRawTranscript() const { return m_lastRawTranscript; }
    QString lastTranscript() const { return m_lastTranscript; }
    QString lastInjectedVia() const { return m_lastInjectedVia; }
    QString partialTranscript() const { return m_partialTranscript; }
    QString glossaryPath() const { return m_glossaryPath; }
    QStringList glossaryTerms() const { return m_glossaryTerms; }
    QVariantMap glossaryReplacements() const { return m_glossaryReplacements; }
    QString socketPath() const { return m_socketPath; }

    Q_INVOKABLE void connectToDaemon();
    Q_INVOKABLE void startDaemon();
    Q_INVOKABLE void restartDaemon();
    Q_INVOKABLE void toggle();
    Q_INVOKABLE void start();
    Q_INVOKABLE void stop();
    Q_INVOKABLE void setLanguage(const QString &language);
    Q_INVOKABLE void setTierMode(const QString &mode);
    Q_INVOKABLE void setEngine(const QString &engineId);
    Q_INVOKABLE void setAutoInject(bool enabled);
    Q_INVOKABLE void setCorrectSentences(bool enabled);
    Q_INVOKABLE void installCorrector();
    // The view opened, a dictation may follow: the daemon gets the corrector ready
    Q_INVOKABLE void prepare();
    Q_INVOKABLE void saveGlossary(const QStringList &terms, const QVariantMap &replacements);
    Q_INVOKABLE void reloadHardware();
    Q_INVOKABLE void installEngine(const QString &engineId = {});
    Q_INVOKABLE void openGlossaryFile();

signals:
    void stateChanged();
    void levelChanged();
    void transcriptChanged();
    void glossaryChanged();
    void installChanged();

private:
    void sendCommand(const QString &cmd, const QJsonObject &extra = {});
    void handleMessage(const QJsonObject &obj);
    void applyStatus(const QJsonObject &obj);
    void scheduleReconnect();
    static QString defaultSocketPath();
    static QString findDaemonExecutable();

    QString m_socketPath;
    QLocalSocket *m_socket = nullptr;
    QTimer *m_reconnectTimer = nullptr;
    QByteArray m_buffer;
    int m_nextId = 1;

    bool m_connected = false;
    QString m_daemonState = QStringLiteral("offline");
    QString m_errorMessage;
    QString m_language = QStringLiteral("fr");
    QString m_tierMode = QStringLiteral("auto");
    int m_hardwareTier = 0;
    int m_effectiveTier = 0;
    QString m_tierReason;
    QString m_gpuName;
    int m_gpuVramMb = 0;
    QString m_cudaStatus;
    QString m_cudaDetail;
    QString m_captureBackend;
    QString m_injectionBackend;
    bool m_autoInject = true;
    bool m_correctSentences = true;
    bool m_correctorInstalled = false;
    QString m_correctorDevice;
    QString m_engineId;
    QString m_engineName;
    bool m_engineAvailable = false;
    QString m_engineHint;
    bool m_engineCanInstall = false;
    QString m_engineInstallSize;
    bool m_installing = false;
    int m_installProgress = 0;
    QString m_installMessage;
    QVariantList m_engines;
    qreal m_micLevel = 0.0;
    QString m_lastRawTranscript;
    QString m_lastTranscript;
    QString m_lastInjectedVia;
    QString m_partialTranscript;
    QString m_glossaryPath;
    QStringList m_glossaryTerms;
    QVariantMap m_glossaryReplacements;
};
