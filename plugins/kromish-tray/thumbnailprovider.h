#pragma once

#include <QObject>
#include <QQmlParserStatus>
#include <QString>
#include <QUrl>
#include <QtQml/qqmlregistration.h>

// Returns the local Freedesktop thumbnail PNG path for url if cached and not older than srcMtimeSec (or if srcMtimeSec <= 0).
QString freedesktopThumbPath(const QUrl &url, qint64 srcMtimeSec);

// Registers the "kromishthumb" QQuickAsyncImageProvider on the QML engine so QML Image
// elements can load file thumbnails asynchronously on a background thread.
// QML completes objects in reverse order of creation: a list declared after the registrar asks for its
// images before the provider exists. Image sources must therefore wait for "ready".
class ThumbnailRegistrar : public QObject, public QQmlParserStatus
{
    Q_OBJECT
    Q_INTERFACES(QQmlParserStatus)
    QML_ELEMENT
    Q_PROPERTY(bool ready READ isReady NOTIFY readyChanged)

public:
    explicit ThumbnailRegistrar(QObject *parent = nullptr);
    void classBegin() override;
    void componentComplete() override;
    bool isReady() const { return m_ready; }
    // Whether a thumbnail can be made for this file: cheap, from its name and the thumbnail cache only
    Q_INVOKABLE bool canThumbnail(const QString &fileUrl) const;

signals:
    void readyChanged();

private:
    void register_();
    bool m_ready = false;
};
