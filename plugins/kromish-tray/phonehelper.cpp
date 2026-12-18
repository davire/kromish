#include "phonehelper.h"

#include <QDateTime>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusPendingCall>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QDir>
#include <QFileInfo>
#include <QMetaObject>
#include <QPointer>
#include <QThreadPool>
#include <QTimer>
#include <QUrl>
#include <QVariantMap>

#include <algorithm>

namespace {
constexpr auto kKdeConnectService = "org.kde.kdeconnect";

bool isImageSuffix(const QString &suffix)
{
    const QString s = suffix.toLower();
    return s == QLatin1String("jpg") || s == QLatin1String("jpeg") || s == QLatin1String("png")
        || s == QLatin1String("webp") || s == QLatin1String("gif") || s == QLatin1String("heic");
}

bool isIgnoredDownload(const QString &name)
{
    return name.startsWith(QLatin1Char('.')) || name.endsWith(QLatin1String(".tmp"), Qt::CaseInsensitive)
        || name.endsWith(QLatin1String(".crdownload"), Qt::CaseInsensitive)
        || name.endsWith(QLatin1String(".part"), Qt::CaseInsensitive);
}

struct ScannedEntry {
    QString name;
    QString path;
    bool isImage = false;
    QString kind;
    qint64 mtime = 0;
};

QList<ScannedEntry> scanFolder(const QString &dirPath, bool imagesOnly, const QString &kind, int maxTake)
{
    QList<ScannedEntry> out;
    QDir dir(dirPath);
    if (!dir.exists()) return out;

    // Never use QDir::Time over SFTP: stat()ing thousands of photos saturates sshfs/kdeconnectd.
    // Sorting by Name | Reversed uses readdir only and puts PXL_YYYYMMDD / IMG_YYYYMMDD newest-first.
    const QStringList names = dir.entryList(QDir::Files | QDir::NoDotAndDotDot, QDir::Name | QDir::Reversed);
    int inspected = 0;
    for (const QString &name : names) {
        if (isIgnoredDownload(name)) continue;
        const QFileInfo fi(dir.absoluteFilePath(name));
        const bool img = isImageSuffix(fi.suffix());
        if (imagesOnly && !img) continue;

        ScannedEntry e;
        e.name = name;
        e.path = fi.absoluteFilePath();
        e.isImage = img;
        e.kind = kind;
        e.mtime = fi.lastModified().toMSecsSinceEpoch();
        out.append(e);
        if (++inspected >= 16) break;
    }
    std::sort(out.begin(), out.end(), [](const ScannedEntry &a, const ScannedEntry &b) {
        return a.mtime > b.mtime;
    });
    if (out.size() > maxTake) out.resize(maxTake);
    return out;
}
} // namespace

PhoneHelper::PhoneHelper(QObject *parent)
    : QObject(parent)
{
}

void PhoneHelper::ensureSubscribed(const QString &deviceId)
{
    if (deviceId.isEmpty() || m_subscribed.contains(deviceId)) return;
    m_subscribed.insert(deviceId);

    const QString path = QStringLiteral("/modules/kdeconnect/devices/%1/connectivity_report").arg(deviceId);
    QDBusConnection::sessionBus().connect(
        QString::fromLatin1(kKdeConnectService),
        path,
        QStringLiteral("org.kde.kdeconnect.device.connectivity_report"),
        QStringLiteral("refreshed"),
        this,
        SLOT(onConnectivityRefreshed(QString,int))
    );
}

void PhoneHelper::onConnectivityRefreshed(const QString &type, int strength)
{
    // Re-query any known devices asynchronously, or parse the sender path if needed.
    const auto keys = m_subscribed;
    for (const QString &id : keys) {
        refreshConnectivity(id);
    }
    Q_UNUSED(type)
    Q_UNUSED(strength)
}

void PhoneHelper::refreshConnectivity(const QString &deviceId)
{
    if (deviceId.isEmpty()) return;
    ensureSubscribed(deviceId);

    const QString path = QStringLiteral("/modules/kdeconnect/devices/%1/connectivity_report").arg(deviceId);
    QDBusMessage msg = QDBusMessage::createMethodCall(
        QString::fromLatin1(kKdeConnectService),
        path,
        QStringLiteral("org.freedesktop.DBus.Properties"),
        QStringLiteral("GetAll")
    );
    msg << QStringLiteral("org.kde.kdeconnect.device.connectivity_report");

    auto *watcher = new QDBusPendingCallWatcher(QDBusConnection::sessionBus().asyncCall(msg), this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this, [this, watcher, deviceId]() {
        watcher->deleteLater();
        QDBusPendingReply<QVariantMap> reply = *watcher;
        if (reply.isError()) return;

        const QVariantMap props = reply.value();
        ConnectivityInfo info;
        info.type = props.value(QStringLiteral("cellularNetworkType")).toString();
        info.strength = props.value(QStringLiteral("cellularNetworkStrength"), -1).toInt();
        info.icon = props.value(QStringLiteral("iconName")).toString();
        m_connectivity.insert(deviceId, info);
        emit connectivityUpdated(deviceId);
    });
}

QString PhoneHelper::networkType(const QString &deviceId) const
{
    return m_connectivity.value(deviceId).type;
}

int PhoneHelper::networkStrength(const QString &deviceId) const
{
    return m_connectivity.value(deviceId).strength;
}

QString PhoneHelper::networkIcon(const QString &deviceId) const
{
    return m_connectivity.value(deviceId).icon;
}

void PhoneHelper::sendText(const QString &deviceId, const QString &text)
{
    if (deviceId.isEmpty() || text.isEmpty()) return;
    const QString path = QStringLiteral("/modules/kdeconnect/devices/%1/share").arg(deviceId);
    QDBusMessage msg = QDBusMessage::createMethodCall(
        QString::fromLatin1(kKdeConnectService),
        path,
        QStringLiteral("org.kde.kdeconnect.device.share"),
        QStringLiteral("shareText")
    );
    msg << text;
    QDBusConnection::sessionBus().asyncCall(msg);
}

void PhoneHelper::sendTextToDefaultPhone(const QString &text)
{
    if (text.isEmpty()) return;
    QDBusMessage msg = QDBusMessage::createMethodCall(
        QString::fromLatin1(kKdeConnectService),
        QStringLiteral("/modules/kdeconnect"),
        QStringLiteral("org.kde.kdeconnect.daemon"),
        QStringLiteral("devices")
    );
    msg << true << true; // onlyPaired, onlyReachable
    auto *watcher = new QDBusPendingCallWatcher(QDBusConnection::sessionBus().asyncCall(msg), this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this, [this, watcher, text]() {
        watcher->deleteLater();
        QDBusPendingReply<QStringList> reply = *watcher;
        if (reply.isError() || reply.value().isEmpty()) return;
        sendText(reply.value().first(), text);
    });
}

void PhoneHelper::sendClipboard(const QString &deviceId)
{
    if (deviceId.isEmpty()) return;
    const QString path = QStringLiteral("/modules/kdeconnect/devices/%1/clipboard").arg(deviceId);
    QDBusMessage msg = QDBusMessage::createMethodCall(
        QString::fromLatin1(kKdeConnectService),
        path,
        QStringLiteral("org.kde.kdeconnect.device.clipboard"),
        QStringLiteral("sendClipboard")
    );
    QDBusConnection::sessionBus().asyncCall(msg);
}

QString PhoneHelper::sftpState(const QString &deviceId) const
{
    return m_sftp.value(deviceId).state;
}

QString PhoneHelper::sftpError(const QString &deviceId) const
{
    return m_sftp.value(deviceId).error;
}

bool PhoneHelper::isRefreshing(const QString &deviceId) const
{
    return m_sftp.value(deviceId).refreshing;
}

QVariantList PhoneHelper::recentFiles(const QString &deviceId) const
{
    return m_sftp.value(deviceId).files;
}

void PhoneHelper::ensureSftpSubscribed(const QString &deviceId)
{
    if (deviceId.isEmpty() || m_sftpSubscribed.contains(deviceId)) return;
    m_sftpSubscribed.insert(deviceId);

    const QString path = QStringLiteral("/modules/kdeconnect/devices/%1/sftp").arg(deviceId);
    auto bus = QDBusConnection::sessionBus();
    bus.connect(QString::fromLatin1(kKdeConnectService), path,
                QStringLiteral("org.kde.kdeconnect.device.sftp"), QStringLiteral("mounted"),
                this, SLOT(onSftpMounted()));
    bus.connect(QString::fromLatin1(kKdeConnectService), path,
                QStringLiteral("org.kde.kdeconnect.device.sftp"), QStringLiteral("unmounted"),
                this, SLOT(onSftpUnmounted()));
}

void PhoneHelper::onSftpMounted()
{
    for (auto it = m_sftp.begin(); it != m_sftp.end(); ++it) {
        if (it.value().state == QLatin1String("mounting")) {
            fetchMountPointAndScan(it.key());
        }
    }
}

void PhoneHelper::onSftpUnmounted()
{
    for (auto it = m_sftp.begin(); it != m_sftp.end(); ++it) {
        it.value().state = QStringLiteral("idle");
        it.value().refreshing = false;
        it.value().files.clear();
        emit recentFilesUpdated(it.key());
    }
}

void PhoneHelper::refreshRecentFiles(const QString &deviceId, bool force)
{
    if (deviceId.isEmpty()) return;
    ensureSftpSubscribed(deviceId);

    SftpInfo &info = m_sftp[deviceId];
    if (info.scanning) return;
    const qint64 nowMs = QDateTime::currentMSecsSinceEpoch();
    if (!force && info.state == QLatin1String("ready") && (nowMs - info.lastScanMs) < 30000) {
        return;
    }
    info.refreshing = true;
    emit recentFilesUpdated(deviceId);

    const QString path = QStringLiteral("/modules/kdeconnect/devices/%1/sftp").arg(deviceId);
    QDBusMessage msg = QDBusMessage::createMethodCall(
        QString::fromLatin1(kKdeConnectService),
        path,
        QStringLiteral("org.kde.kdeconnect.device.sftp"),
        QStringLiteral("isMounted")
    );
    auto *watcher = new QDBusPendingCallWatcher(QDBusConnection::sessionBus().asyncCall(msg), this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this, [this, watcher, deviceId]() {
        watcher->deleteLater();
        QDBusPendingReply<bool> reply = *watcher;
        if (reply.isError()) {
            SftpInfo &st = m_sftp[deviceId];
            st.state = QStringLiteral("unavailable");
            st.error = QStringLiteral("SFTP plugin unavailable");
            st.refreshing = false;
            st.files.clear();
            emit recentFilesUpdated(deviceId);
            return;
        }

        if (reply.value()) {
            fetchMountPointAndScan(deviceId);
            return;
        }

        // Auto-mount asynchronously, with a timeout fallback so UI never hangs
        SftpInfo &st = m_sftp[deviceId];
        st.state = QStringLiteral("mounting");
        st.error.clear();
        emit recentFilesUpdated(deviceId);

        const QString sftpPath = QStringLiteral("/modules/kdeconnect/devices/%1/sftp").arg(deviceId);
        QDBusMessage mountMsg = QDBusMessage::createMethodCall(
            QString::fromLatin1(kKdeConnectService),
            sftpPath,
            QStringLiteral("org.kde.kdeconnect.device.sftp"),
            QStringLiteral("mount")
        );
        auto *mountWatcher = new QDBusPendingCallWatcher(QDBusConnection::sessionBus().asyncCall(mountMsg), this);
        connect(mountWatcher, &QDBusPendingCallWatcher::finished, this, [this, mountWatcher, deviceId]() {
            mountWatcher->deleteLater();
            QDBusPendingReply<> mountReply = *mountWatcher;
            if (mountReply.isError()) {
                queryMountError(deviceId);
            }
        });

        QPointer<PhoneHelper> self(this);
        QTimer::singleShot(8000, this, [self, deviceId]() {
            if (!self) return;
            if (self->m_sftp.value(deviceId).state == QLatin1String("mounting")) {
                self->queryMountError(deviceId);
            }
        });
    });
}

void PhoneHelper::queryMountError(const QString &deviceId)
{
    const QString path = QStringLiteral("/modules/kdeconnect/devices/%1/sftp").arg(deviceId);
    QDBusMessage msg = QDBusMessage::createMethodCall(
        QString::fromLatin1(kKdeConnectService),
        path,
        QStringLiteral("org.kde.kdeconnect.device.sftp"),
        QStringLiteral("getMountError")
    );
    auto *watcher = new QDBusPendingCallWatcher(QDBusConnection::sessionBus().asyncCall(msg), this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this, [this, watcher, deviceId]() {
        watcher->deleteLater();
        QDBusPendingReply<QString> reply = *watcher;
        SftpInfo &st = m_sftp[deviceId];
        st.state = QStringLiteral("unavailable");
        const QString err = reply.isError() ? QString() : reply.value().trimmed();
        st.error = err.isEmpty() ? QStringLiteral("Could not mount phone storage") : err;
        st.refreshing = false;
        st.files.clear();
        emit recentFilesUpdated(deviceId);
    });
}

void PhoneHelper::fetchMountPointAndScan(const QString &deviceId)
{
    const QString path = QStringLiteral("/modules/kdeconnect/devices/%1/sftp").arg(deviceId);
    QDBusMessage msg = QDBusMessage::createMethodCall(
        QString::fromLatin1(kKdeConnectService),
        path,
        QStringLiteral("org.kde.kdeconnect.device.sftp"),
        QStringLiteral("mountPoint")
    );
    auto *watcher = new QDBusPendingCallWatcher(QDBusConnection::sessionBus().asyncCall(msg), this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this, [this, watcher, deviceId, path]() {
        watcher->deleteLater();
        QDBusPendingReply<QString> reply = *watcher;
        if (reply.isError() || reply.value().isEmpty()) {
            queryMountError(deviceId);
            return;
        }
        const QString mp = reply.value();
        QDBusMessage dirMsg = QDBusMessage::createMethodCall(
            QString::fromLatin1(kKdeConnectService),
            path,
            QStringLiteral("org.kde.kdeconnect.device.sftp"),
            QStringLiteral("getDirectories")
        );
        auto *dirWatcher = new QDBusPendingCallWatcher(QDBusConnection::sessionBus().asyncCall(dirMsg), this);
        connect(dirWatcher, &QDBusPendingCallWatcher::finished, this, [this, dirWatcher, deviceId, mp]() {
            dirWatcher->deleteLater();
            QStringList extraDirs;
            QDBusPendingReply<QVariantMap> dirReply = *dirWatcher;
            if (!dirReply.isError()) {
                const QVariantMap dirs = dirReply.value();
                for (auto it = dirs.cbegin(); it != dirs.cend(); ++it) {
                    extraDirs.append(it.key());
                }
            }
            scanMountPointAsync(deviceId, mp, extraDirs);
        });
    });
}

void PhoneHelper::scanMountPointAsync(const QString &deviceId, const QString &mountPoint, const QStringList &extraDirs)
{
    SftpInfo &st = m_sftp[deviceId];
    if (st.scanning) return;
    st.scanning = true;

    QPointer<PhoneHelper> self(this);
    QThreadPool::globalInstance()->start([self, deviceId, mountPoint, extraDirs]() {
        QList<ScannedEntry> collected;

        QStringList roots = {mountPoint, mountPoint + QStringLiteral("/primary")};
        for (const QString &d : extraDirs) {
            if (!d.isEmpty() && !roots.contains(d)) roots.append(d);
        }
        QDir rootDir(mountPoint);
        const QStringList subDirs = rootDir.entryList(QDir::Dirs | QDir::NoDotAndDotDot);
        for (const QString &sub : subDirs) {
            const QString candidate = mountPoint + QLatin1Char('/') + sub;
            if (!roots.contains(candidate)) roots.append(candidate);
        }

        const QStringList photoRel = {
            QStringLiteral(""),
            QStringLiteral("DCIM/Camera"),
            QStringLiteral("DCIM"),
            QStringLiteral("Pictures/Screenshots"),
            QStringLiteral("Pictures")
        };
        const QStringList dlRel = {
            QStringLiteral("Download"),
            QStringLiteral("Downloads")
        };

        for (const QString &r : roots) {
            for (const QString &rel : photoRel) {
                const QString target = rel.isEmpty() ? r : (r + QLatin1Char('/') + rel);
                // Only scan root directly if its folder name suggests photos/camera
                if (rel.isEmpty() && !r.contains(QLatin1String("Camera"), Qt::CaseInsensitive)
                    && !r.contains(QLatin1String("DCIM"), Qt::CaseInsensitive)
                    && !r.contains(QLatin1String("Pictures"), Qt::CaseInsensitive)) {
                    continue;
                }
                collected.append(scanFolder(target, true, QStringLiteral("photo"), 4));
                if (collected.size() >= 4) break;
            }
            if (collected.size() >= 4) break;
        }

        QList<ScannedEntry> downloads;
        for (const QString &r : roots) {
            for (const QString &rel : dlRel) {
                downloads.append(scanFolder(r + QLatin1Char('/') + rel, false, QStringLiteral("download"), 4));
                if (downloads.size() >= 4) break;
            }
            if (downloads.size() >= 4) break;
        }
        collected.append(downloads);

        std::sort(collected.begin(), collected.end(), [](const ScannedEntry &a, const ScannedEntry &b) {
            return a.mtime > b.mtime;
        });

        QVariantList result;
        QSet<QString> seenPaths;
        for (const ScannedEntry &e : collected) {
            if (seenPaths.contains(e.path)) continue;
            seenPaths.insert(e.path);
            QVariantMap m;
            m.insert(QStringLiteral("name"), e.name);
            m.insert(QStringLiteral("path"), e.path);
            m.insert(QStringLiteral("url"), QUrl::fromLocalFile(e.path).toString());
            m.insert(QStringLiteral("isImage"), e.isImage);
            m.insert(QStringLiteral("kind"), e.kind);
            result.append(m);
            if (result.size() >= 6) break;
        }

        if (!self) return;
        QMetaObject::invokeMethod(self, [self, deviceId, result]() {
            if (!self) return;
            SftpInfo &info = self->m_sftp[deviceId];
            info.scanning = false;
            info.refreshing = false;
            info.state = QStringLiteral("ready");
            info.error.clear();
            info.files = result;
            info.lastScanMs = QDateTime::currentMSecsSinceEpoch();
            emit self->recentFilesUpdated(deviceId);
        }, Qt::QueuedConnection);
    });
}
