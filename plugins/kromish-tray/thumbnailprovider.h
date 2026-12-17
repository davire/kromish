#pragma once

#include <QObject>
#include <QQmlParserStatus>
#include <QtQml/qqmlregistration.h>

// Registers the "kromishthumb" QQuickAsyncImageProvider on the QML engine so QML Image
// elements can load file thumbnails asynchronously on a background thread.
class ThumbnailRegistrar : public QObject, public QQmlParserStatus
{
    Q_OBJECT
    Q_INTERFACES(QQmlParserStatus)
    QML_ELEMENT

public:
    explicit ThumbnailRegistrar(QObject *parent = nullptr);
    void classBegin() override {}
    void componentComplete() override;
};
