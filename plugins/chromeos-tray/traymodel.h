#pragma once

#include <QAbstractListModel>
#include <QDBusArgument>
#include <QImage>
#include <QList>
#include <QPointer>
#include <QString>
#include <QtQml/qqmlregistration.h>

class DBusMenuImporter;

struct SNIPixmap {
    int width = 0;
    int height = 0;
    QByteArray data;
};
Q_DECLARE_METATYPE(SNIPixmap)
Q_DECLARE_METATYPE(QList<SNIPixmap>)

struct SNIToolTip {
    QString iconName;
    QList<SNIPixmap> iconPixmap;
    QString title;
    QString subTitle;
};
Q_DECLARE_METATYPE(SNIToolTip)

struct TrayItem {
    QString key;          // service + path
    QString service;
    QString objectPath;
    QString interfaceName;
    QString id;
    QString title;
    QString status;
    QString iconName;
    QString iconDataUrl;
    QString tooltip;
    QString menuPath;
};

class TrayModel : public QAbstractListModel
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(int count READ rowCount NOTIFY countChanged)
    Q_PROPERTY(bool screenLockInhibited READ screenLockInhibited WRITE setScreenLockInhibited NOTIFY screenLockInhibitedChanged)

public:
    enum Roles {
        ItemIdRole = Qt::UserRole + 1,
        TitleRole,
        StatusRole,
        IconNameRole,
        IconDataUrlRole,
        TooltipRole,
        KeyRole,
        HasMenuRole
    };

    explicit TrayModel(QObject *parent = nullptr);
    ~TrayModel() override;

    int rowCount(const QModelIndex &parent = QModelIndex()) const override;
    QVariant data(const QModelIndex &index, int role = Qt::DisplayRole) const override;
    QHash<int, QByteArray> roleNames() const override;

    Q_INVOKABLE void activate(int index);
    Q_INVOKABLE void secondaryActivate(int index);
    Q_INVOKABLE void contextMenu(int index);
    Q_INVOKABLE void refresh();
    Q_INVOKABLE QString formatTimeZone(const QString &tzId) const;
    Q_INVOKABLE QVariantList listWifiNetworks() const;
    Q_INVOKABLE void connectWifi(const QString &ssid) const;

    bool screenLockInhibited() const { return m_screenLockInhibited; }
    void setScreenLockInhibited(bool inhibited);

signals:
    void countChanged();
    void screenLockInhibitedChanged();

private slots:
    void onItemRegistered(const QString &serviceAndPath);
    void onItemUnregistered(const QString &serviceAndPath);

private:
    void registerHost();
    void fetchItems();
    void addItem(const QString &serviceAndPath);
    void fetchProperties(const QString &key, const QString &service, const QString &path, const QString &iface);
    QImage pixmapArgToImage(const QDBusArgument &arg) const;
    QImage pixmapsToImage(const QList<SNIPixmap> &pixmaps) const;
    QImage resolveIconImage(const QString &iconName, const QString &themePath) const;
    QString toMonochromeDataUrl(const QImage &src) const;
    QString cleanDisplayName(const QString &title, const QString &tooltipTitle, const QString &id) const;

    QList<TrayItem> m_items;
    QPointer<DBusMenuImporter> m_menuImporter;
    bool m_screenLockInhibited = false;
    uint m_screenSaverCookie = 0;
    uint m_powerMgmtCookie = 0;
};
