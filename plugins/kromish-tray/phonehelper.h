#pragma once

#include <QHash>
#include <QObject>
#include <QSet>
#include <QVariantList>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>

// Asynchronous D-Bus helper for KDE Connect (connectivity, clipboard, SFTP recent files).
class PhoneHelper : public QObject
{
    Q_OBJECT
    QML_ELEMENT

public:
    explicit PhoneHelper(QObject *parent = nullptr);

    // Starts an async refresh of connectivity_report for deviceId; emits connectivityUpdated when ready.
    Q_INVOKABLE void refreshConnectivity(const QString &deviceId);
    Q_INVOKABLE QString networkType(const QString &deviceId) const;
    Q_INVOKABLE int networkStrength(const QString &deviceId) const;
    Q_INVOKABLE QString networkIcon(const QString &deviceId) const;

    Q_INVOKABLE void sendText(const QString &deviceId, const QString &text);
    Q_INVOKABLE void sendTextToDefaultPhone(const QString &text);
    Q_INVOKABLE void sendClipboard(const QString &deviceId);

    // Auto-mounts SFTP if needed (failure-aware) and scans latest photos/downloads off the UI thread.
    Q_INVOKABLE void refreshRecentFiles(const QString &deviceId, bool force = false);
    Q_INVOKABLE QString sftpState(const QString &deviceId) const; // "idle", "mounting", "ready", "unavailable"
    Q_INVOKABLE QString sftpError(const QString &deviceId) const;
    // From a refresh until the list is ready or the storage is found unavailable
    Q_INVOKABLE bool isRefreshing(const QString &deviceId) const;
    Q_INVOKABLE QVariantList recentFiles(const QString &deviceId) const;

signals:
    void connectivityUpdated(const QString &deviceId);
    void recentFilesUpdated(const QString &deviceId);

private:
    struct ConnectivityInfo {
        QString type;
        int strength = -1;
        QString icon;
    };
    struct SftpInfo {
        QString state = QStringLiteral("idle");
        QString error;
        QVariantList files;
        QStringList photoDirs;
        QStringList downloadDirs;
        bool cacheLoaded = false;
        bool scanning = false;
        bool refreshing = false;
        qint64 lastScanMs = 0;
    };
    QHash<QString, ConnectivityInfo> m_connectivity;
    mutable QHash<QString, SftpInfo> m_sftp;
    QSet<QString> m_subscribed;
    QSet<QString> m_sftpSubscribed;

    void ensureCacheLoaded(const QString &deviceId) const;
    void ensureSubscribed(const QString &deviceId);
    void ensureSftpSubscribed(const QString &deviceId);
    void fetchMountPointAndScan(const QString &deviceId);
    void scanMountPointAsync(const QString &deviceId, const QString &mountPoint, const QStringList &extraDirs);
    void queryMountError(const QString &deviceId);

private slots:
    void onConnectivityRefreshed(const QString &type, int strength);
    void onSftpMounted();
    void onSftpUnmounted();
};
