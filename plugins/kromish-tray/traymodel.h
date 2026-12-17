#pragma once

#include <QAbstractListModel>
#include <QColor>
#include <QDBusArgument>
#include <QFileSystemWatcher>
#include <QImage>
#include <QList>
#include <QPointer>
#include <QString>
#include <QVariantMap>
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

struct KeyboardLayoutInfo {
    QString shortName;
    QString variantName;
    QString longName;
};
Q_DECLARE_METATYPE(KeyboardLayoutInfo)
Q_DECLARE_METATYPE(QList<KeyboardLayoutInfo>)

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
    Q_PROPERTY(QVariantList keyboardLayouts READ keyboardLayouts NOTIFY keyboardLayoutsChanged)
    Q_PROPERTY(int currentLayoutIndex READ currentLayoutIndex NOTIFY currentLayoutChanged)
    Q_PROPERTY(QString currentLayoutCode READ currentLayoutCode NOTIFY currentLayoutChanged)
    Q_PROPERTY(QString powerProfile READ powerProfile WRITE setPowerProfile NOTIFY powerProfileChanged)
    Q_PROPERTY(QColor accentColor READ accentColor NOTIFY accentColorChanged)
    Q_PROPERTY(QColor accentTextColor READ accentTextColor NOTIFY accentColorChanged)
    Q_PROPERTY(QColor accentPrimaryColor READ accentPrimaryColor NOTIFY accentColorChanged)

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
    Q_INVOKABLE QVariantList listVpnConnections() const;
    Q_INVOKABLE void toggleVpn(const QString &name, bool activate, const QString &type) const;
    Q_INVOKABLE QVariantList listCastDevices() const;
    Q_INVOKABLE bool castDiscoveryAvailable() const;
    Q_INVOKABLE QVariantMap activeNetworks() const;
    Q_INVOKABLE QVariantMap processInfo(int pid) const;
    Q_INVOKABLE void setKeyboardLayout(int index);
    Q_INVOKABLE int phoneBattery(const QString &deviceId) const;
    Q_INVOKABLE bool phoneCharging(const QString &deviceId) const;
    Q_INVOKABLE QString formatFileOpenedTime(const QString &urlOrPath) const;
    Q_INVOKABLE void refreshAccentColor();
    Q_INVOKABLE void enableTaskShortcuts();
    Q_INVOKABLE void enableClipboardShortcut();

    QColor accentColor() const { return m_accentColor; }
    QColor accentTextColor() const { return m_accentTextColor; }
    QColor accentPrimaryColor() const { return m_accentPrimaryColor; }

    QString powerProfile() const { return m_powerProfile; }
    void setPowerProfile(const QString &profile);

    QVariantList keyboardLayouts() const { return m_keyboardLayouts; }
    int currentLayoutIndex() const { return m_currentLayoutIndex; }
    QString currentLayoutCode() const;

    bool screenLockInhibited() const { return m_screenLockInhibited; }
    void setScreenLockInhibited(bool inhibited);

signals:
    void countChanged();
    void screenLockInhibitedChanged();
    void keyboardLayoutsChanged();
    void currentLayoutChanged();
    void powerProfileChanged();
    void accentColorChanged();
    void taskShortcutTriggered(int index);
    void clipboardShortcutTriggered();

private slots:
    void onItemRegistered(const QString &serviceAndPath);
    void onItemUnregistered(const QString &serviceAndPath);
    void onItemUpdated();
    void onKeyboardLayoutChanged(uint index);
    void refreshKeyboardLayouts();
    void onGlobalShortcutPressed(const QString &componentUnique, const QString &shortcutUnique, qlonglong timestamp);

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
    void applyScreenLockInhibition(bool inhibited);

    QList<TrayItem> m_items;
    QPointer<DBusMenuImporter> m_menuImporter;
    bool m_screenLockInhibited = false;
    uint m_screenSaverCookie = 0;
    uint m_powerMgmtCookie = 0;
    QVariantList m_keyboardLayouts;
    int m_currentLayoutIndex = 0;
    QString m_powerProfile = QStringLiteral("balanced");
    QColor m_accentColor = QColor(QStringLiteral("#A8C7FA"));
    QColor m_accentTextColor = QColor(QStringLiteral("#041E49"));
    QColor m_accentPrimaryColor = QColor(QStringLiteral("#0B57D0"));
    QFileSystemWatcher m_configWatcher;
    bool m_taskShortcutsEnabled = false;
    bool m_clipboardShortcutEnabled = false;
};
