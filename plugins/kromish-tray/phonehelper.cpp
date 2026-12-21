#include "phonehelper.h"
#include "thumbnailprovider.h"

#include <QCryptographicHash>
#include <QDateTime>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusPendingCall>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QMetaObject>
#include <QPointer>
#include <QSaveFile>
#include <QStandardPaths>
#include <QThreadPool>
#include <QTimer>
#include <QUrl>
#include <QVariantMap>

#include <algorithm>

namespace {
constexpr auto kKdeConnectService = "org.kde.kdeconnect";

QString deviceCachePath(const QString &deviceId)
{
    QString safe;
    safe.reserve(deviceId.size());
    for (const QChar c : deviceId) {
        if (c.isLetterOrNumber() || c == QLatin1Char('-') || c == QLatin1Char('_')) {
            safe.append(c);
        }
    }
    if (safe.isEmpty() || safe != deviceId) {
        safe = QString::fromLatin1(QCryptographicHash::hash(deviceId.toUtf8(), QCryptographicHash::Sha1).toHex());
    }
    const QString dir = QStandardPaths::writableLocation(QStandardPaths::GenericCacheLocation)
        + QStringLiteral("/kromish/phone-recent");
    return dir + QLatin1Char('/') + safe + QStringLiteral(".json");
}

QString cachedThumbUrl(const QUrl &url, qint64 mtimeMs)
{
    const QString thumb = freedesktopThumbPath(url, mtimeMs > 0 ? mtimeMs / 1000 : 0);
    return thumb.isEmpty() ? QString() : QUrl::fromLocalFile(thumb).toString();
}

void saveDeviceCache(const QString &deviceId, const QVariantList &files,
                     const QStringList &photoDirs, const QStringList &downloadDirs)
{
    const QString path = deviceCachePath(deviceId);
    const QFileInfo fi(path);
    if (!QDir().mkpath(fi.absolutePath())) return;

    QJsonArray arr;
    for (const QVariant &v : files) {
        const QVariantMap m = v.toMap();
        QJsonObject obj;
        obj.insert(QStringLiteral("name"), m.value(QStringLiteral("name")).toString());
        obj.insert(QStringLiteral("path"), m.value(QStringLiteral("path")).toString());
        obj.insert(QStringLiteral("url"), m.value(QStringLiteral("url")).toString());
        obj.insert(QStringLiteral("isImage"), m.value(QStringLiteral("isImage")).toBool());
        obj.insert(QStringLiteral("kind"), m.value(QStringLiteral("kind")).toString());
        obj.insert(QStringLiteral("mtime"), static_cast<double>(m.value(QStringLiteral("mtime")).toLongLong()));
        arr.append(obj);
    }

    QJsonObject root;
    root.insert(QStringLiteral("files"), arr);
    root.insert(QStringLiteral("photoDirs"), QJsonArray::fromStringList(photoDirs));
    root.insert(QStringLiteral("downloadDirs"), QJsonArray::fromStringList(downloadDirs));

    QSaveFile f(path);
    if (f.open(QIODevice::WriteOnly)) {
        f.write(QJsonDocument(root).toJson(QJsonDocument::Compact));
        f.commit();
    }
}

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

void PhoneHelper::ensureCacheLoaded(const QString &deviceId) const
{
    if (deviceId.isEmpty()) return;
    SftpInfo &info = m_sftp[deviceId];
    if (info.cacheLoaded) return;
    info.cacheLoaded = true;

    QFile f(deviceCachePath(deviceId));
    if (!f.open(QIODevice::ReadOnly)) return;
    const QJsonDocument doc = QJsonDocument::fromJson(f.readAll());
    if (!doc.isObject()) return;

    const QJsonObject root = doc.object();
    const QJsonArray photoArr = root.value(QStringLiteral("photoDirs")).toArray();
    for (const QJsonValue &v : photoArr) {
        const QString d = v.toString();
        if (!d.isEmpty()) info.photoDirs.append(d);
    }
    const QJsonArray dlArr = root.value(QStringLiteral("downloadDirs")).toArray();
    for (const QJsonValue &v : dlArr) {
        const QString d = v.toString();
        if (!d.isEmpty()) info.downloadDirs.append(d);
    }
    const QJsonArray filesArr = root.value(QStringLiteral("files")).toArray();
    for (const QJsonValue &v : filesArr) {
        const QJsonObject obj = v.toObject();
        const QString urlStr = obj.value(QStringLiteral("url")).toString();
        if (urlStr.isEmpty()) continue;
        const qint64 mtime = static_cast<qint64>(obj.value(QStringLiteral("mtime")).toDouble());
        const bool isImg = obj.value(QStringLiteral("isImage")).toBool();

        QVariantMap m;
        m.insert(QStringLiteral("name"), obj.value(QStringLiteral("name")).toString());
        m.insert(QStringLiteral("path"), obj.value(QStringLiteral("path")).toString());
        m.insert(QStringLiteral("url"), urlStr);
        m.insert(QStringLiteral("isImage"), isImg);
        m.insert(QStringLiteral("kind"), obj.value(QStringLiteral("kind")).toString());
        m.insert(QStringLiteral("mtime"), mtime);
        if (isImg) {
            const QString thumb = cachedThumbUrl(QUrl(urlStr), mtime);
            if (!thumb.isEmpty()) m.insert(QStringLiteral("thumbUrl"), thumb);
        }
        info.files.append(m);
    }
}

QVariantList PhoneHelper::recentFiles(const QString &deviceId) const
{
    ensureCacheLoaded(deviceId);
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
        // Keep cached files visible (stale-while-revalidate); only reset mount/freshness state.
        it.value().state = QStringLiteral("idle");
        it.value().refreshing = false;
        it.value().lastScanMs = 0;
        emit recentFilesUpdated(it.key());
    }
}

void PhoneHelper::refreshRecentFiles(const QString &deviceId, bool force)
{
    if (deviceId.isEmpty()) return;
    ensureCacheLoaded(deviceId);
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

    const QStringList cachedPhotoDirs = st.photoDirs;
    const QStringList cachedDlDirs = st.downloadDirs;

    QPointer<PhoneHelper> self(this);
    QThreadPool::globalInstance()->start([self, deviceId, mountPoint, extraDirs, cachedPhotoDirs, cachedDlDirs]() {
        const QString mountPrefix = mountPoint.endsWith(QLatin1Char('/')) ? mountPoint : (mountPoint + QLatin1Char('/'));
        auto underMount = [&](const QString &d) {
            return !d.isEmpty() && (d == mountPoint || d.startsWith(mountPrefix));
        };

        QList<ScannedEntry> collected;
        QStringList foundPhotoDirs;
        QStringList foundDlDirs;

        // Fast path: probe memoized directories first to avoid sshfs round-trips on every scan.
        for (const QString &dir : cachedPhotoDirs) {
            if (!underMount(dir)) continue;
            const auto entries = scanFolder(dir, true, QStringLiteral("photo"), 4);
            if (!entries.isEmpty()) {
                foundPhotoDirs.append(dir);
                collected.append(entries);
            }
            if (collected.size() >= 4) break;
        }
        QList<ScannedEntry> downloads;
        for (const QString &dir : cachedDlDirs) {
            if (!underMount(dir)) continue;
            const auto entries = scanFolder(dir, false, QStringLiteral("download"), 4);
            if (!entries.isEmpty()) {
                foundDlDirs.append(dir);
                downloads.append(entries);
            }
            if (downloads.size() >= 4) break;
        }

        // Fallback discovery if either memoized list missed (first run, moved mount point, or empty cache).
        if (foundPhotoDirs.isEmpty() || foundDlDirs.isEmpty()) {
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

            if (foundPhotoDirs.isEmpty()) {
                const QStringList photoRel = {
                    QStringLiteral(""),
                    QStringLiteral("DCIM/Camera"),
                    QStringLiteral("DCIM"),
                    QStringLiteral("Pictures/Screenshots"),
                    QStringLiteral("Pictures")
                };
                for (const QString &r : roots) {
                    for (const QString &rel : photoRel) {
                        const QString target = rel.isEmpty() ? r : (r + QLatin1Char('/') + rel);
                        if (rel.isEmpty() && !r.contains(QLatin1String("Camera"), Qt::CaseInsensitive)
                            && !r.contains(QLatin1String("DCIM"), Qt::CaseInsensitive)
                            && !r.contains(QLatin1String("Pictures"), Qt::CaseInsensitive)) {
                            continue;
                        }
                        const auto entries = scanFolder(target, true, QStringLiteral("photo"), 4);
                        if (!entries.isEmpty()) {
                            if (!foundPhotoDirs.contains(target)) foundPhotoDirs.append(target);
                            collected.append(entries);
                        }
                        if (collected.size() >= 4) break;
                    }
                    if (collected.size() >= 4) break;
                }
            }

            if (foundDlDirs.isEmpty()) {
                const QStringList dlRel = {
                    QStringLiteral("Download"),
                    QStringLiteral("Downloads")
                };
                for (const QString &r : roots) {
                    for (const QString &rel : dlRel) {
                        const QString target = r + QLatin1Char('/') + rel;
                        const auto entries = scanFolder(target, false, QStringLiteral("download"), 4);
                        if (!entries.isEmpty()) {
                            if (!foundDlDirs.contains(target)) foundDlDirs.append(target);
                            downloads.append(entries);
                        }
                        if (downloads.size() >= 4) break;
                    }
                    if (downloads.size() >= 4) break;
                }
            }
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
            const QUrl fileUrl = QUrl::fromLocalFile(e.path);
            QVariantMap m;
            m.insert(QStringLiteral("name"), e.name);
            m.insert(QStringLiteral("path"), e.path);
            m.insert(QStringLiteral("url"), fileUrl.toString());
            m.insert(QStringLiteral("isImage"), e.isImage);
            m.insert(QStringLiteral("kind"), e.kind);
            m.insert(QStringLiteral("mtime"), e.mtime);
            if (e.isImage) {
                const QString thumb = cachedThumbUrl(fileUrl, e.mtime);
                if (!thumb.isEmpty()) m.insert(QStringLiteral("thumbUrl"), thumb);
            }
            result.append(m);
            if (result.size() >= 6) break;
        }

        // Persist metadata and discovered directories off the UI thread.
        saveDeviceCache(deviceId, result, foundPhotoDirs, foundDlDirs);

        if (!self) return;
        QMetaObject::invokeMethod(self, [self, deviceId, result, foundPhotoDirs, foundDlDirs]() {
            if (!self) return;
            SftpInfo &info = self->m_sftp[deviceId];
            info.scanning = false;
            info.refreshing = false;
            info.state = QStringLiteral("ready");
            info.error.clear();
            info.files = result;
            info.photoDirs = foundPhotoDirs;
            info.downloadDirs = foundDlDirs;
            info.lastScanMs = QDateTime::currentMSecsSinceEpoch();
            emit self->recentFilesUpdated(deviceId);
        }, Qt::QueuedConnection);
    });
}
