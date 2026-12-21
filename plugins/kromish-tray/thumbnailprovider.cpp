#include "thumbnailprovider.h"

#include <QCryptographicHash>
#include <QDir>
#include <QFileInfo>
#include <QImage>
#include <QImageReader>
#include <QMimeDatabase>
#include <QProcess>
#include <QQmlEngine>
#include <QQuickAsyncImageProvider>
#include <QQuickImageResponse>
#include <QRunnable>
#include <QSaveFile>
#include <QStandardPaths>
#include <QTemporaryDir>
#include <QThreadPool>
#include <QUrl>

namespace {

QImage loadFreedesktopCache(const QUrl &url, const QFileInfo &fi)
{
    const QString path = freedesktopThumbPath(url, fi.lastModified().toSecsSinceEpoch());
    if (path.isEmpty()) return {};
    QImage img(path);
    return img.isNull() ? QImage{} : img;
}

void saveFreedesktopCache(const QUrl &url, const QImage &img, qint64 srcMtimeSec, int targetSide)
{
    if (img.isNull() || srcMtimeSec <= 0 || !url.isLocalFile()) return;
    // Standard Freedesktop buckets: normal (<=128px) and large (<=256px)
    const QString sub = targetSide <= 128 ? QStringLiteral("normal") : QStringLiteral("large");
    const QString dirPath = QStandardPaths::writableLocation(QStandardPaths::GenericCacheLocation)
        + QStringLiteral("/thumbnails/") + sub;
    if (!QDir().mkpath(dirPath)) return;

    const QByteArray hash = QCryptographicHash::hash(url.toEncoded(), QCryptographicHash::Md5).toHex();
    const QString outPath = QStringLiteral("%1/%2.png").arg(dirPath, QLatin1String(hash));

    QImage tagged = img;
    tagged.setText(QStringLiteral("Thumb::URI"), QString::fromLatin1(url.toEncoded()));
    tagged.setText(QStringLiteral("Thumb::MTime"), QString::number(srcMtimeSec));

    QSaveFile file(outPath);
    if (file.open(QIODevice::WriteOnly) && tagged.save(&file, "PNG")) {
        file.commit();
    }
}

QImage generateThumbnail(const QString &rawId, const QSize &requestedSize)
{
    const QString decoded = QUrl::fromPercentEncoding(rawId.toUtf8());
    QUrl url(decoded);
    if (!url.isValid() || !url.isLocalFile()) {
        url = QUrl::fromLocalFile(decoded);
    }
    const QString localPath = url.toLocalFile();
    QFileInfo fi(localPath);
    if (!fi.exists() || !fi.isFile()) return {};

    if (QImage cached = loadFreedesktopCache(url, fi); !cached.isNull()) {
        return cached;
    }

    const int targetSide = qBound(64, qMax(requestedSize.width(), requestedSize.height()) > 0
                                          ? qMax(requestedSize.width(), requestedSize.height())
                                          : 256,
                                  512);
    const qint64 srcMtimeSec = fi.lastModified().toSecsSinceEpoch();

    QMimeDatabase db;
    const QMimeType mime = db.mimeTypeForFile(localPath);

    if (mime.name().startsWith(QStringLiteral("image/"))) {
        QImageReader reader(localPath);
        reader.setAutoTransform(true);
        const QSize orig = reader.size();
        if (orig.isValid()) {
            reader.setScaledSize(orig.scaled(targetSide, targetSide, Qt::KeepAspectRatio));
        }
        QImage img = reader.read();
        if (!img.isNull()) {
            saveFreedesktopCache(url, img, srcMtimeSec, targetSide);
        }
        return img;
    }

    if (mime.inherits(QStringLiteral("application/pdf"))) {
        const QString pdftoppm = QStandardPaths::findExecutable(QStringLiteral("pdftoppm"));
        if (!pdftoppm.isEmpty()) {
            QTemporaryDir tmp;
            if (tmp.isValid()) {
                const QString prefix = tmp.path() + QStringLiteral("/page");
                QProcess proc;
                proc.start(pdftoppm, {
                    QStringLiteral("-png"),
                    QStringLiteral("-f"), QStringLiteral("1"),
                    QStringLiteral("-l"), QStringLiteral("1"),
                    QStringLiteral("-singlefile"),
                    QStringLiteral("-scale-to"), QString::number(targetSide),
                    localPath,
                    prefix
                });
                if (proc.waitForFinished(3000) && proc.exitCode() == 0) {
                    QImage img(prefix + QStringLiteral(".png"));
                    if (!img.isNull()) {
                        saveFreedesktopCache(url, img, srcMtimeSec, targetSide);
                        return img;
                    }
                }
            }
        }
    }

    return {};
}

class ThumbResponse : public QQuickImageResponse, public QRunnable
{
public:
    ThumbResponse(QString id, QSize requestedSize)
        : m_id(std::move(id)), m_requestedSize(requestedSize)
    {
        setAutoDelete(false);
    }

    QQuickTextureFactory *textureFactory() const override
    {
        return m_image.isNull() ? nullptr : QQuickTextureFactory::textureFactoryForImage(m_image);
    }

    QString errorString() const override { return m_error; }

    void cancel() override { m_cancelled.storeRelaxed(1); }

    void run() override
    {
        if (!m_cancelled.loadRelaxed()) {
            m_image = generateThumbnail(m_id, m_requestedSize);
            if (m_image.isNull()) {
                m_error = QStringLiteral("No thumbnail");
            }
        }
        emit finished();
    }

private:
    QString m_id;
    QSize m_requestedSize;
    QImage m_image;
    QString m_error;
    QAtomicInt m_cancelled;
};

class ThumbProvider : public QQuickAsyncImageProvider
{
public:
    QQuickImageResponse *requestImageResponse(const QString &id, const QSize &requestedSize) override
    {
        auto *resp = new ThumbResponse(id, requestedSize);
        QThreadPool::globalInstance()->start(resp);
        return resp;
    }
};

} // namespace

QString freedesktopThumbPath(const QUrl &url, qint64 srcMtimeSec)
{
    if (!url.isValid() || !url.isLocalFile()) return {};
    const QByteArray hash = QCryptographicHash::hash(url.toEncoded(), QCryptographicHash::Md5).toHex();
    const QString cacheRoot = QStandardPaths::writableLocation(QStandardPaths::GenericCacheLocation)
        + QStringLiteral("/thumbnails");

    for (const char *sub : {"large", "normal"}) {
        const QString path = QStringLiteral("%1/%2/%3.png").arg(cacheRoot, QLatin1String(sub), QLatin1String(hash));
        QFileInfo thumbInfo(path);
        if (thumbInfo.exists() && (srcMtimeSec <= 0 || thumbInfo.lastModified().toSecsSinceEpoch() >= srcMtimeSec)) {
            return path;
        }
    }
    return {};
}

ThumbnailRegistrar::ThumbnailRegistrar(QObject *parent)
    : QObject(parent)
{
}

// As early as possible: the engine is known as soon as the object exists
void ThumbnailRegistrar::classBegin()
{
    register_();
}

void ThumbnailRegistrar::componentComplete()
{
    register_();
}

bool ThumbnailRegistrar::canThumbnail(const QString &fileUrl) const
{
    const QUrl url(fileUrl);
    if (!url.isLocalFile()) return false;
    const QFileInfo info(url.toLocalFile());
    if (!info.isFile()) return false;
    const QMimeType mime = QMimeDatabase().mimeTypeForFile(info, QMimeDatabase::MatchExtension);
    if (mime.name().startsWith(QStringLiteral("image/")) || mime.inherits(QStringLiteral("application/pdf"))) return true;
    return !loadFreedesktopCache(url, info).isNull();
}

void ThumbnailRegistrar::register_()
{
    if (m_ready) return;
    QQmlEngine *engine = qmlEngine(this);
    if (!engine) return;
    if (!engine->imageProvider(QStringLiteral("kromishthumb"))) {
        engine->addImageProvider(QStringLiteral("kromishthumb"), new ThumbProvider());
    }
    m_ready = true;
    emit readyChanged();
}
