#pragma once

#include <QAbstractListModel>
#include <QColor>
#include <QDBusArgument>
#include <QDateTime>
#include <QFileSystemWatcher>
#include <QImage>
#include <QList>
#include <QHash>
#include <QPointer>
#include <QString>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>
#include <memory>

class DBusMenuImporter;
class ScreenLockInhibitor;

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
    QImage icon;          // original, to redraw when the theme changes
    QString iconDataUrl;      // greys, for the theme
    QString iconColorDataUrl; // as sent by the application
    QString tooltip;
    QString menuPath;
};

// Receives the change signals of one tray item. D-Bus knows which item a receiver is for, whatever name
// the application registered under: comparing names ourselves fails, as signals carry the unique one.
class TrayItemSignals : public QObject
{
    Q_OBJECT

public:
    using QObject::QObject;

signals:
    void changed();
};

class TrayModel : public QAbstractListModel
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(int count READ rowCount NOTIFY countChanged)
    Q_PROPERTY(bool screenLockInhibited READ screenLockInhibited WRITE setScreenLockInhibited NOTIFY screenLockInhibitedChanged)
    // End of the inhibition, invalid when it has none
    Q_PROPERTY(QDateTime screenLockUntil READ screenLockUntil NOTIFY screenLockInhibitedChanged)
    // Draws the tray icons for a dark background
    Q_PROPERTY(bool darkIcons READ darkIcons WRITE setDarkIcons NOTIFY darkIconsChanged)
    Q_PROPERTY(QVariantList wifiNetworks READ wifiNetworks NOTIFY wifiNetworksChanged)
    Q_PROPERTY(bool wifiScanning READ wifiScanning NOTIFY wifiScanningChanged)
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
        IconColorDataUrlRole,
        AlertingRole,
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
    Q_INVOKABLE void refreshWifiNetworks();
    Q_INVOKABLE void connectWifi(const QString &ssid) const;
    Q_INVOKABLE QVariantList listVpnConnections() const;
    Q_INVOKABLE void toggleVpn(const QString &name, bool activate, const QString &type) const;
    Q_INVOKABLE QVariantList listCastDevices() const;
    Q_INVOKABLE bool castDiscoveryAvailable() const;
    Q_INVOKABLE QVariantMap activeNetworks() const;
    Q_INVOKABLE QVariantMap processInfo(int pid) const;
    Q_INVOKABLE QVariant resolveTaskIcon(const QVariant &decoration, int pid, const QString &launcherUrl = QString()) const;
    Q_INVOKABLE bool isApplication(const QString &desktopEntry) const;
    Q_INVOKABLE void setKeyboardLayout(int index);
    Q_INVOKABLE int phoneBattery(const QString &deviceId) const;
    Q_INVOKABLE bool phoneCharging(const QString &deviceId) const;
    Q_INVOKABLE QString formatFileOpenedTime(const QString &urlOrPath) const;
    Q_INVOKABLE void refreshAccentColor();
    Q_INVOKABLE void enableTaskShortcuts();
    Q_INVOKABLE void enableClipboardShortcut();
    Q_INVOKABLE void enableActivityShortcuts();
    Q_INVOKABLE void keepAwake(int minutes); // 0: no limit
    Q_INVOKABLE void showVolume(int percent) const;

    QColor accentColor() const { return m_accentColor; }
    QColor accentTextColor() const { return m_accentTextColor; }
    QColor accentPrimaryColor() const { return m_accentPrimaryColor; }

    QString powerProfile() const { return m_powerProfile; }
    void setPowerProfile(const QString &profile);

    QVariantList keyboardLayouts() const { return m_keyboardLayouts; }
    int currentLayoutIndex() const { return m_currentLayoutIndex; }
    QString currentLayoutCode() const;

    bool darkIcons() const { return m_darkIcons; }
    void setDarkIcons(bool dark);

    QVariantList wifiNetworks() const { return m_wifiNetworks; }
    bool wifiScanning() const { return m_wifiScanning; }

    bool screenLockInhibited() const;
    QDateTime screenLockUntil() const;
    void setScreenLockInhibited(bool inhibited);

signals:
    void countChanged();
    void darkIconsChanged();
    void wifiNetworksChanged();
    void wifiScanningChanged();
    void screenLockInhibitedChanged();
    void keyboardLayoutsChanged();
    void currentLayoutChanged();
    void powerProfileChanged();
    void accentColorChanged();
    void taskShortcutTriggered(int index);
    void clipboardShortcutTriggered();
    void activitySwitchPreviousTriggered();
    void activitySwitcherOpenTriggered();

private slots:
    void onItemRegistered(const QString &serviceAndPath);
    void onItemUnregistered(const QString &serviceAndPath);
    void onKeyboardLayoutChanged(uint index);
    void refreshKeyboardLayouts();
    void onGlobalShortcutPressed(const QString &componentUnique, const QString &shortcutUnique, qlonglong timestamp);

private:
    void registerHost();
    void registerShortcut(const QStringList &actionId, const QList<int> &keys);
    void fetchItems();
    void addItem(const QString &serviceAndPath);
    void refreshItem(const QString &key);
    void listWifi(const QString &rescan);
    void fetchProperties(const QString &key, const QString &service, const QString &path, const QString &iface);
    QImage pixmapArgToImage(const QDBusArgument &arg) const;
    QImage pixmapsToImage(const QList<SNIPixmap> &pixmaps) const;
    QImage resolveIconImage(const QString &iconName, const QString &themePath) const;
    QString toMonochromeDataUrl(const QImage &src) const;
    QString cleanDisplayName(const QString &title, const QString &tooltipTitle, const QString &id) const;

    QList<TrayItem> m_items;
    QHash<QString, TrayItemSignals *> m_registered; // by key: the items that exist, even before their properties arrive
    bool m_darkIcons = false;
    QVariantList m_wifiNetworks;
    bool m_wifiScanning = false;
    QPointer<DBusMenuImporter> m_menuImporter;
    std::shared_ptr<ScreenLockInhibitor> m_screenLock;
    QVariantList m_keyboardLayouts;
    int m_currentLayoutIndex = 0;
    QString m_powerProfile = QStringLiteral("balanced");
    QColor m_accentColor = QColor(QStringLiteral("#A8C7FA"));
    QColor m_accentTextColor = QColor(QStringLiteral("#041E49"));
    QColor m_accentPrimaryColor = QColor(QStringLiteral("#0B57D0"));
    QFileSystemWatcher m_configWatcher;
    bool m_taskShortcutsEnabled = false;
    bool m_clipboardShortcutEnabled = false;
    bool m_activityShortcutsEnabled = false;
    mutable QHash<QString, QString> m_exeIconCache;
    mutable qint64 m_exeIconCacheMs = 0;
};
