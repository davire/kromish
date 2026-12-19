#include "traymodel.h"

#include "dictationshortcut.h"

#include "screenlockinhibitor.h"

#include <QAction>
#include <QBuffer>
#include <QCoreApplication>
#include <QCursor>
#include <QDBusConnection>
#include <QDBusInterface>
#include <QDBusMessage>
#include <QDBusMetaType>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QDBusReply>
#include <QDir>
#include <QDirIterator>
#include <QDateTime>
#include <QFile>
#include <QFileInfo>
#include <QHash>
#include <QIcon>
#include <QImage>
#include <QMenu>
#include <QProcess>
#include <QRegularExpression>
#include <QSet>
#include <QSettings>
#include <QStandardPaths>
#include <QTimeZone>
#include <QUrl>
#include <QtEndian>

#include <array>

#include <unistd.h>

#include <dbusmenuimporter.h>

const QDBusArgument &operator>>(const QDBusArgument &arg, SNIPixmap &pix)
{
    arg.beginStructure();
    arg >> pix.width >> pix.height >> pix.data;
    arg.endStructure();
    return arg;
}

QDBusArgument &operator<<(QDBusArgument &arg, const SNIPixmap &pix)
{
    arg.beginStructure();
    arg << pix.width << pix.height << pix.data;
    arg.endStructure();
    return arg;
}

const QDBusArgument &operator>>(const QDBusArgument &arg, SNIToolTip &tt)
{
    arg.beginStructure();
    arg >> tt.iconName >> tt.iconPixmap >> tt.title >> tt.subTitle;
    arg.endStructure();
    return arg;
}

QDBusArgument &operator<<(QDBusArgument &arg, const SNIToolTip &tt)
{
    arg.beginStructure();
    arg << tt.iconName << tt.iconPixmap << tt.title << tt.subTitle;
    arg.endStructure();
    return arg;
}

const QDBusArgument &operator>>(const QDBusArgument &arg, KeyboardLayoutInfo &kl)
{
    arg.beginStructure();
    arg >> kl.shortName >> kl.variantName >> kl.longName;
    arg.endStructure();
    return arg;
}

QDBusArgument &operator<<(QDBusArgument &arg, const KeyboardLayoutInfo &kl)
{
    arg.beginStructure();
    arg << kl.shortName << kl.variantName << kl.longName;
    arg.endStructure();
    return arg;
}

TrayModel::TrayModel(QObject *parent)
    : QAbstractListModel(parent)
{
    qDBusRegisterMetaType<SNIPixmap>();
    qDBusRegisterMetaType<QList<SNIPixmap>>();
    qDBusRegisterMetaType<SNIToolTip>();
    qDBusRegisterMetaType<KeyboardLayoutInfo>();
    qDBusRegisterMetaType<QList<KeyboardLayoutInfo>>();

    registerHost();
    fetchItems();
    refreshKeyboardLayouts();
    refreshAccentColor();

    const QString cfgDir = QStandardPaths::writableLocation(QStandardPaths::ConfigLocation);
    const QString appletsRc = cfgDir + QStringLiteral("/plasma-org.kde.plasma.desktop-appletsrc");
    const QString kdeGlobals = cfgDir + QStringLiteral("/kdeglobals");
    if (QFileInfo::exists(appletsRc)) m_configWatcher.addPath(appletsRc);
    if (QFileInfo::exists(kdeGlobals)) m_configWatcher.addPath(kdeGlobals);
    connect(&m_configWatcher, &QFileSystemWatcher::fileChanged, this, [this](const QString &path) {
        if (!m_configWatcher.files().contains(path) && QFileInfo::exists(path)) {
            m_configWatcher.addPath(path);
        }
        refreshAccentColor();
    });

    m_screenLock = ScreenLockInhibitor::shared();
    connect(m_screenLock.get(), &ScreenLockInhibitor::activeChanged, this, &TrayModel::screenLockInhibitedChanged);

    auto bus = QDBusConnection::sessionBus();
    bus.connect(QStringLiteral("org.kde.keyboard"),
                QStringLiteral("/Layouts"),
                QStringLiteral("org.kde.KeyboardLayouts"),
                QStringLiteral("layoutChanged"),
                this,
                SLOT(onKeyboardLayoutChanged(uint)));
    bus.connect(QStringLiteral("org.kde.keyboard"),
                QStringLiteral("/Layouts"),
                QStringLiteral("org.kde.KeyboardLayouts"),
                QStringLiteral("layoutListChanged"),
                this,
                SLOT(refreshKeyboardLayouts()));
    bus.connect(QStringLiteral("org.kde.StatusNotifierWatcher"),
                QStringLiteral("/StatusNotifierWatcher"),
                QStringLiteral("org.kde.StatusNotifierWatcher"),
                QStringLiteral("StatusNotifierItemRegistered"),
                this,
                SLOT(onItemRegistered(QString)));

    bus.connect(QStringLiteral("org.kde.StatusNotifierWatcher"),
                QStringLiteral("/StatusNotifierWatcher"),
                QStringLiteral("org.kde.StatusNotifierWatcher"),
                QStringLiteral("StatusNotifierItemUnregistered"),
                this,
                SLOT(onItemUnregistered(QString)));
}

TrayModel::~TrayModel() = default;

int TrayModel::rowCount(const QModelIndex &parent) const
{
    if (parent.isValid()) return 0;
    return m_items.size();
}

QVariant TrayModel::data(const QModelIndex &index, int role) const
{
    if (!index.isValid() || index.row() < 0 || index.row() >= m_items.size()) {
        return {};
    }
    const auto &item = m_items.at(index.row());
    switch (role) {
    case ItemIdRole:
        return item.id;
    case TitleRole:
        return item.title;
    case StatusRole:
        return item.status;
    case IconNameRole:
        return item.iconName;
    case IconDataUrlRole:
        return item.iconDataUrl;
    case IconColorDataUrlRole:
        return item.iconColorDataUrl;
    case AlertingRole:
        return item.status == QLatin1String("NeedsAttention");
    case TooltipRole:
        return item.tooltip.isEmpty() ? item.title : item.tooltip;
    case KeyRole:
        return item.key;
    case HasMenuRole:
        return !item.menuPath.isEmpty();
    default:
        return {};
    }
}

QHash<int, QByteArray> TrayModel::roleNames() const
{
    return {
        {ItemIdRole, "itemId"},
        {TitleRole, "title"},
        {StatusRole, "status"},
        {IconNameRole, "iconName"},
        {IconDataUrlRole, "iconDataUrl"},
        {IconColorDataUrlRole, "iconColorDataUrl"},
        {AlertingRole, "alerting"},
        {TooltipRole, "tooltip"},
        {KeyRole, "key"},
        {HasMenuRole, "hasMenu"}
    };
}

void TrayModel::registerHost()
{
    const QString hostName = QStringLiteral("org.kde.StatusNotifierHost-%1")
                                 .arg(QCoreApplication::applicationPid());
    auto bus = QDBusConnection::sessionBus();
    bus.registerService(hostName);

    QDBusMessage msg = QDBusMessage::createMethodCall(
        QStringLiteral("org.kde.StatusNotifierWatcher"),
        QStringLiteral("/StatusNotifierWatcher"),
        QStringLiteral("org.kde.StatusNotifierWatcher"),
        QStringLiteral("RegisterStatusNotifierHost"));
    msg << hostName;
    bus.asyncCall(msg);
}

void TrayModel::refresh()
{
    beginResetModel();
    m_items.clear();
    qDeleteAll(m_registered);
    m_registered.clear();
    endResetModel();
    emit countChanged();
    fetchItems();
}

void TrayModel::fetchItems()
{
    QDBusInterface watcher(QStringLiteral("org.kde.StatusNotifierWatcher"),
                           QStringLiteral("/StatusNotifierWatcher"),
                           QStringLiteral("org.kde.StatusNotifierWatcher"),
                           QDBusConnection::sessionBus());
    if (!watcher.isValid()) return;

    const QStringList items = watcher.property("RegisteredStatusNotifierItems").toStringList();
    for (const QString &entry : items) {
        addItem(entry);
    }
}

void TrayModel::onItemRegistered(const QString &serviceAndPath)
{
    addItem(serviceAndPath);
}

void TrayModel::onItemUnregistered(const QString &serviceAndPath)
{
    delete m_registered.take(serviceAndPath); // a reply still on its way will be ignored

    for (int i = 0; i < m_items.size(); ++i) {
        if (m_items.at(i).key == serviceAndPath) {
            beginRemoveRows(QModelIndex(), i, i);
            m_items.removeAt(i);
            endRemoveRows();
            emit countChanged();
            return;
        }
    }
}

void TrayModel::addItem(const QString &serviceAndPath)
{
    if (m_registered.contains(serviceAndPath)) return;

    const int slashIdx = serviceAndPath.indexOf(QLatin1Char('/'));
    if (slashIdx <= 0) return;

    const QString service = serviceAndPath.left(slashIdx);
    const QString path = serviceAndPath.mid(slashIdx);

    auto *signalsOfItem = new TrayItemSignals(this);
    connect(signalsOfItem, &TrayItemSignals::changed, this, [this, serviceAndPath]() { refreshItem(serviceAndPath); });
    auto bus = QDBusConnection::sessionBus();
    for (const QString &iface : {QStringLiteral("org.kde.StatusNotifierItem"), QStringLiteral("org.freedesktop.StatusNotifierItem")}) {
        for (const QString &sig : {QStringLiteral("NewIcon"), QStringLiteral("NewTitle"), QStringLiteral("NewStatus"), QStringLiteral("NewToolTip"), QStringLiteral("NewAttentionIcon")}) {
            bus.connect(service, path, iface, sig, signalsOfItem, SIGNAL(changed()));
        }
    }
    m_registered.insert(serviceAndPath, signalsOfItem);
    fetchProperties(serviceAndPath, service, path, QStringLiteral("org.kde.StatusNotifierItem"));
}

void TrayModel::refreshItem(const QString &key)
{
    for (const auto &it : m_items) {
        if (it.key == key) {
            fetchProperties(it.key, it.service, it.objectPath, it.interfaceName);
            return;
        }
    }
}

namespace {

QImage iconSized(const QImage &src)
{
    const QImage img = src.convertToFormat(QImage::Format_ARGB32);
    return img.width() > 48 || img.height() > 48 ? img.scaled(48, 48, Qt::KeepAspectRatio, Qt::SmoothTransformation) : img;
}

QString toDataUrl(const QImage &img)
{
    if (img.isNull()) return {};
    QByteArray png;
    QBuffer buffer(&png);
    buffer.open(QIODevice::WriteOnly);
    img.save(&buffer, "PNG");
    return QStringLiteral("data:image/png;base64,") + QString::fromLatin1(png.toBase64());
}

} // namespace

void TrayModel::fetchProperties(const QString &key, const QString &service, const QString &path, const QString &iface)
{
    QDBusMessage msg = QDBusMessage::createMethodCall(
        service, path,
        QStringLiteral("org.freedesktop.DBus.Properties"),
        QStringLiteral("GetAll"));
    msg << iface;

    auto *watcher = new QDBusPendingCallWatcher(QDBusConnection::sessionBus().asyncCall(msg), this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this, [this, watcher, key, service, path, iface]() {
        watcher->deleteLater();
        if (!m_registered.contains(key)) return; // closed in the meantime
        QDBusPendingReply<QVariantMap> reply = *watcher;
        if (reply.isError()) {
            if (iface == QLatin1String("org.kde.StatusNotifierItem")) {
                fetchProperties(key, service, path, QStringLiteral("org.freedesktop.StatusNotifierItem"));
            }
            return;
        }

        const QVariantMap props = reply.value();
        TrayItem item;
        item.key = key;
        item.service = service;
        item.objectPath = path;
        item.interfaceName = iface;
        item.id = props.value(QStringLiteral("Id")).toString();
        item.status = props.value(QStringLiteral("Status")).toString();

        // Parse ToolTip for better human-readable name & fallback icon
        QString ttTitle;
        QString ttIconName;
        QImage ttImage;
        if (props.contains(QStringLiteral("ToolTip"))) {
            const QVariant ttVar = props.value(QStringLiteral("ToolTip"));
            if (ttVar.canConvert<QDBusArgument>()) {
                SNIToolTip tt;
                ttVar.value<QDBusArgument>() >> tt;
                ttTitle = tt.title;
                ttIconName = tt.iconName;
                ttImage = pixmapsToImage(tt.iconPixmap);
                item.tooltip = tt.title;
            }
        }

        const QString rawTitle = props.value(QStringLiteral("Title")).toString();
        item.title = cleanDisplayName(rawTitle, ttTitle, item.id);

        const QString themePath = props.value(QStringLiteral("IconThemePath")).toString();
        QString rawIcon = props.value(QStringLiteral("IconName")).toString();
        if (item.status == QLatin1String("NeedsAttention")) {
            const QString attIcon = props.value(QStringLiteral("AttentionIconName")).toString();
            if (!attIcon.isEmpty()) rawIcon = attIcon;
        }
        if (rawIcon.isEmpty()) rawIcon = ttIconName;
        item.iconName = rawIcon;

        // Resolve QImage from IconPixmap -> AttentionIconPixmap -> IconName/ThemePath -> ToolTip
        QImage iconImg;
        if (item.status == QLatin1String("NeedsAttention") && props.contains(QStringLiteral("AttentionIconPixmap"))) {
            const QVariant v = props.value(QStringLiteral("AttentionIconPixmap"));
            if (v.canConvert<QDBusArgument>()) iconImg = pixmapArgToImage(v.value<QDBusArgument>());
        }
        if (iconImg.isNull() && props.contains(QStringLiteral("IconPixmap"))) {
            const QVariant v = props.value(QStringLiteral("IconPixmap"));
            if (v.canConvert<QDBusArgument>()) iconImg = pixmapArgToImage(v.value<QDBusArgument>());
        }
        if (iconImg.isNull() && !rawIcon.isEmpty()) {
            iconImg = resolveIconImage(rawIcon, themePath);
        }
        if (iconImg.isNull() && !ttImage.isNull()) {
            iconImg = ttImage;
        }
        item.icon = iconImg;
        item.iconDataUrl = toMonochromeDataUrl(iconImg);
        item.iconColorDataUrl = toDataUrl(iconSized(iconImg));

        if (props.contains(QStringLiteral("Menu"))) {
            const QVariant menuVar = props.value(QStringLiteral("Menu"));
            if (menuVar.canConvert<QDBusObjectPath>()) {
                item.menuPath = menuVar.value<QDBusObjectPath>().path();
            } else {
                item.menuPath = menuVar.toString();
            }
        }

        for (int i = 0; i < m_items.size(); ++i) {
            if (m_items.at(i).key == key) {
                m_items[i] = item;
                emit dataChanged(index(i), index(i));
                return;
            }
        }

        const int row = m_items.size();
        beginInsertRows(QModelIndex(), row, row);
        m_items.append(item);
        endInsertRows();
        emit countChanged();
    });
}

QString TrayModel::cleanDisplayName(const QString &title, const QString &tooltipTitle, const QString &id) const
{
    auto isUgly = [](const QString &s) {
        return s.isEmpty() || s.startsWith(QLatin1String("chrome_status_icon")) ||
               s.startsWith(QLatin1String("org.kde.StatusNotifierItem")) ||
               s.startsWith(QLatin1Char(':'));
    };

    if (title == QLatin1String("JavaEmbeddedFrame")) return QStringLiteral("JDownloader");
    if (title == QLatin1String("Aucun message non lu") || title.contains(QLatin1String("message non lu"), Qt::CaseInsensitive)) {
        if (id.contains(QLatin1String("slack"), Qt::CaseInsensitive) || id.startsWith(QLatin1String("chrome_status_icon"))) {
            return QStringLiteral("Slack");
        }
    }
    if (!isUgly(title)) return title;
    if (!isUgly(tooltipTitle)) return tooltipTitle;

    QString cleaned = id;
    cleaned.replace(QLatin1String("org.kde.StatusNotifierItem-"), QLatin1String(""));
    cleaned.replace(QLatin1String("org.freedesktop.StatusNotifierItem-"), QLatin1String(""));
    if (cleaned.startsWith(QLatin1String("chrome_status_icon"))) {
        return QStringLiteral("Chrome App");
    }
    if (!cleaned.isEmpty()) {
        cleaned[0] = cleaned[0].toUpper();
    }
    return cleaned.isEmpty() ? QStringLiteral("Application") : cleaned;
}

QImage TrayModel::resolveIconImage(const QString &iconName, const QString &themePath) const
{
    if (iconName.isEmpty()) return {};

    if (QFileInfo::exists(iconName)) {
        return QImage(iconName);
    }

    if (!themePath.isEmpty()) {
        // Direct check
        for (const QString &ext : {QStringLiteral(".svg"), QStringLiteral(".png"), QString()}) {
            const QString candidate = themePath + QLatin1Char('/') + iconName + ext;
            if (QFileInfo::exists(candidate)) {
                QImage img(candidate);
                if (!img.isNull()) return img;
            }
        }
        // Recursive search inside IconThemePath (for hicolor/NxN/apps/...)
        QDirIterator it(themePath, {iconName + QStringLiteral(".*"), iconName},
                        QDir::Files, QDirIterator::Subdirectories);
        if (it.hasNext()) {
            QImage img(it.next());
            if (!img.isNull()) return img;
        }
    }

    const QIcon icon = QIcon::fromTheme(iconName);
    if (!icon.isNull()) {
        return icon.pixmap(48, 48).toImage();
    }
    return {};
}

QImage TrayModel::pixmapArgToImage(const QDBusArgument &arg) const
{
    QList<SNIPixmap> pixmaps;
    arg >> pixmaps;
    return pixmapsToImage(pixmaps);
}

QImage TrayModel::pixmapsToImage(const QList<SNIPixmap> &pixmaps) const
{
    if (pixmaps.isEmpty()) return {};

    const SNIPixmap *best = &pixmaps.first();
    for (const auto &p : pixmaps) {
        if (p.width > best->width) best = &p;
    }
    if (best->width <= 0 || best->height <= 0 || best->data.size() < best->width * best->height * 4) {
        return {};
    }

    QImage img(best->width, best->height, QImage::Format_ARGB32);
    const uchar *src = reinterpret_cast<const uchar *>(best->data.constData());
    for (int y = 0; y < best->height; ++y) {
        QRgb *dst = reinterpret_cast<QRgb *>(img.scanLine(y));
        for (int x = 0; x < best->width; ++x) {
            const int off = (y * best->width + x) * 4;
            dst[x] = qFromBigEndian<quint32>(src + off);
        }
    }
    return img;
}

void TrayModel::setDarkIcons(bool dark)
{
    if (m_darkIcons == dark) return;
    m_darkIcons = dark;
    for (auto &item : m_items) item.iconDataUrl = toMonochromeDataUrl(item.icon);
    if (!m_items.isEmpty()) emit dataChanged(index(0), index(m_items.size() - 1), {IconDataUrlRole});
    emit darkIconsChanged();
}

QString TrayModel::toMonochromeDataUrl(const QImage &src) const
{
    if (src.isNull()) return {};

    QImage img = iconSized(src);

    const auto luminance = [](QRgb px) {
        return (qRed(px) * 299 + qGreen(px) * 587 + qBlue(px) * 114) / 1000;
    };

    // Opaque square on a light background: drop the background, keep the darker drawing as ink.
    const QRgb corner = img.pixel(0, 0);
    const bool opaqueLightBg = qAlpha(corner) >= 200 && luminance(corner) >= 160;

    // Tonal range of the solid pixels, ignoring extremes (outlines, anti-aliasing, stray pixels).
    std::array<int, 256> histogram{};
    int solid = 0;
    for (int y = 0; y < img.height(); ++y) {
        const QRgb *line = reinterpret_cast<const QRgb *>(img.constScanLine(y));
        for (int x = 0; x < img.width(); ++x) {
            if (qAlpha(line[x]) < 200) continue;
            ++histogram[luminance(line[x])];
            ++solid;
        }
    }
    const auto percentile = [&](double fraction) {
        int remaining = qRound(solid * fraction);
        for (int tone = 0; tone < 256; ++tone) {
            remaining -= histogram[tone];
            if (remaining < 0) return tone;
        }
        return 255;
    };
    const int low = percentile(0.12);
    const int range = percentile(0.98) - low;

    // Single-tone glyphs take the text colour of the theme. Others keep their inner drawing as
    // greys, from darkest to lightest, both readable on the background. The gain is capped so
    // that a subtle gradient is not turned into a harsh one.
    constexpr int flatRange = 28;
    const bool flat = range < flatRange;
    const int ink = m_darkIcons ? 227 : 31;
    const int darkest = flat ? ink : (m_darkIcons ? 96 : 31);
    const int lightest = m_darkIcons ? 240 : 228;
    const double gain = flat ? 0.0 : qMin(double(lightest - darkest) / range, 2.5);

    for (int y = 0; y < img.height(); ++y) {
        QRgb *line = reinterpret_cast<QRgb *>(img.scanLine(y));
        for (int x = 0; x < img.width(); ++x) {
            const int lum = luminance(line[x]);
            if (opaqueLightBg) {
                line[x] = qRgba(ink, ink, ink, 255 - lum);
            } else {
                const int grey = qBound(darkest, darkest + qRound((lum - low) * gain), lightest);
                line[x] = qRgba(grey, grey, grey, qAlpha(line[x]));
            }
        }
    }

    return toDataUrl(img);
}

void TrayModel::activate(int idx)
{
    if (idx < 0 || idx >= m_items.size()) return;
    const auto &item = m_items.at(idx);
    const QPoint pos = QCursor::pos();
    QDBusMessage msg = QDBusMessage::createMethodCall(
        item.service, item.objectPath, item.interfaceName, QStringLiteral("Activate"));
    msg << pos.x() << pos.y();
    QDBusConnection::sessionBus().asyncCall(msg);
}

void TrayModel::secondaryActivate(int idx)
{
    if (idx < 0 || idx >= m_items.size()) return;
    const auto &item = m_items.at(idx);
    const QPoint pos = QCursor::pos();
    QDBusMessage msg = QDBusMessage::createMethodCall(
        item.service, item.objectPath, item.interfaceName, QStringLiteral("SecondaryActivate"));
    msg << pos.x() << pos.y();
    QDBusConnection::sessionBus().asyncCall(msg);
}

void TrayModel::contextMenu(int idx)
{
    if (idx < 0 || idx >= m_items.size()) return;
    const auto &item = m_items.at(idx);
    const QPoint pos = QCursor::pos();

    if (!item.menuPath.isEmpty() && item.menuPath != QLatin1String("/NO_DBUSMENU")) {
        if (m_menuImporter) {
            m_menuImporter->deleteLater();
        }
        m_menuImporter = new DBusMenuImporter(item.service, item.menuPath, this);
        QMenu *menu = m_menuImporter->menu();
        if (menu) {
            // libdbusmenu-qt6 relies on QSignalMapper::mapped(int), which Qt 6 removed: no choice would ever
            // reach the application. Submenus report to this menu too. To drop once the library is fixed;
            // tests/tray would then see each choice twice.
            connect(menu, &QMenu::triggered, m_menuImporter, [importer = m_menuImporter.data()](QAction *action) {
                const QVariant id = action->property("_dbusmenu_id");
                if (id.isValid()) QMetaObject::invokeMethod(importer, "sendClickedEvent", Q_ARG(int, id.toInt()));
            });
            m_menuImporter->updateMenu();
            menu->popup(pos);
            return;
        }
    }

    QDBusMessage msg = QDBusMessage::createMethodCall(
        item.service, item.objectPath, item.interfaceName, QStringLiteral("ContextMenu"));
    msg << pos.x() << pos.y();
    QDBusConnection::sessionBus().asyncCall(msg);
}

QString TrayModel::formatTimeZone(const QString &tzId) const
{
    const QTimeZone tz(tzId.toUtf8());
    if (!tz.isValid()) return QStringLiteral("--:--");
    return QDateTime::currentDateTime().toTimeZone(tz).toString(QStringLiteral("HH:mm"));
}

bool TrayModel::screenLockInhibited() const
{
    return m_screenLock->isActive();
}

QDateTime TrayModel::screenLockUntil() const
{
    return m_screenLock->until();
}

void TrayModel::keepAwake(int minutes)
{
    m_screenLock->setActive(true, minutes > 0 ? QDateTime::currentDateTime().addSecs(minutes * 60) : QDateTime());
}

// Plasma's own on-screen volume indicator
void TrayModel::showVolume(int percent) const
{
    QDBusMessage msg = QDBusMessage::createMethodCall(QStringLiteral("org.kde.plasmashell"), QStringLiteral("/org/kde/osdService"),
                                                      QStringLiteral("org.kde.osdService"), QStringLiteral("volumeChanged"));
    msg << percent;
    QDBusConnection::sessionBus().asyncCall(msg);
}

void TrayModel::setScreenLockInhibited(bool inhibited)
{
    m_screenLock->setActive(inhibited);
}

QVariantList TrayModel::listVpnConnections() const
{
    QVariantList result;
    QProcess proc;
    proc.start(QStringLiteral("nmcli"),
               {QStringLiteral("-t"), QStringLiteral("-f"), QStringLiteral("NAME,TYPE,STATE"), QStringLiteral("connection"), QStringLiteral("show")});
    if (!proc.waitForFinished(2000)) {
        return result;
    }
    const QString output = QString::fromUtf8(proc.readAllStandardOutput());
    const QStringList lines = output.split(QLatin1Char('\n'), Qt::SkipEmptyParts);
    for (const QString &line : lines) {
        const QStringList parts = line.split(QLatin1Char(':'));
        if (parts.size() < 3) continue;
        const QString name = parts[0].trimmed();
        const QString type = parts[1].trimmed();
        const QString state = parts[2].trimmed();
        // Cisco's tunnel has its own row, from CiscoVpn
        if (type == QLatin1String("tun") && name.startsWith(QLatin1String("cscotun"))) continue;
        if (type == QLatin1String("vpn") || type == QLatin1String("wireguard") || type == QLatin1String("tun")) {
            QVariantMap entry;
            entry.insert(QStringLiteral("name"), name);
            entry.insert(QStringLiteral("type"), type);
            entry.insert(QStringLiteral("active"), state == QLatin1String("activated"));
            result.append(entry);
        }
    }
    return result;
}

void TrayModel::toggleVpn(const QString &name, bool activate, const QString &type) const
{
    if (name.isEmpty()) return;
    if (type == QLatin1String("tun") && activate) {
        // A tunnel outside NetworkManager is started from its own client
        QProcess::startDetached(QStringLiteral("systemsettings"), {QStringLiteral("kcm_networkmanagement")});
        return;
    }
    QProcess::startDetached(QStringLiteral("nmcli"),
                            {QStringLiteral("connection"), activate ? QStringLiteral("up") : QStringLiteral("down"), name});
}

QVariantList TrayModel::listCastDevices() const
{
    QVariantList result;
    QProcess proc;
    proc.start(QStringLiteral("avahi-browse"),
               {QStringLiteral("-t"), QStringLiteral("-r"), QStringLiteral("-p"), QStringLiteral("_googlecast._tcp")});
    if (!proc.waitForFinished(3000)) {
        return result;
    }
    const QString output = QString::fromUtf8(proc.readAllStandardOutput());
    const QStringList lines = output.split(QLatin1Char('\n'), Qt::SkipEmptyParts);
    QSet<QString> seen;
    static const QRegularExpression fnRe(QStringLiteral("\"fn=([^\"]*)\""));
    static const QRegularExpression mdRe(QStringLiteral("\"md=([^\"]*)\""));
    for (const QString &line : lines) {
        if (!line.startsWith(QLatin1Char('='))) continue;
        const QStringList parts = line.split(QLatin1Char(';'));
        if (parts.size() < 10) continue;
        const QString rawName = parts[3];
        const QString ip = parts[7];
        const QString port = parts[8];
        const QString txt = parts[9];

        auto fnMatch = fnRe.match(txt);
        auto mdMatch = mdRe.match(txt);
        const QString friendlyName = fnMatch.hasMatch() ? fnMatch.captured(1) : rawName;
        const QString modelName = mdMatch.hasMatch() ? mdMatch.captured(1) : QStringLiteral("Google Cast");
        const QString dedupKey = friendlyName + QLatin1Char('|') + ip;
        if (seen.contains(dedupKey)) continue;
        seen.insert(dedupKey);

        QVariantMap entry;
        entry.insert(QStringLiteral("name"), friendlyName);
        entry.insert(QStringLiteral("model"), modelName);
        entry.insert(QStringLiteral("ip"), ip);
        entry.insert(QStringLiteral("port"), port);
        entry.insert(QStringLiteral("isGroup"), modelName.contains(QStringLiteral("Group"), Qt::CaseInsensitive));
        result.append(entry);
    }
    return result;
}

bool TrayModel::castDiscoveryAvailable() const
{
    return !QStandardPaths::findExecutable(QStringLiteral("avahi-browse")).isEmpty();
}

QVariantMap TrayModel::activeNetworks() const
{
    // NAME comes last because it is the only field that may contain (escaped) colons.
    QProcess proc;
    proc.start(QStringLiteral("nmcli"),
               {QStringLiteral("-t"), QStringLiteral("-e"), QStringLiteral("no"), QStringLiteral("-f"),
                QStringLiteral("TYPE,NAME"), QStringLiteral("connection"), QStringLiteral("show"), QStringLiteral("--active")});
    QVariantMap result{{QStringLiteral("wired"), QString()}, {QStringLiteral("wifi"), QString()}};
    if (!proc.waitForFinished(2000)) return result;

    const QString output = QString::fromUtf8(proc.readAllStandardOutput());
    for (const QString &line : output.split(QLatin1Char('\n'), Qt::SkipEmptyParts)) {
        const QString type = line.section(QLatin1Char(':'), 0, 0);
        const QString name = line.section(QLatin1Char(':'), 1);
        if (type == QLatin1String("802-3-ethernet")) result.insert(QStringLiteral("wired"), name);
        else if (type == QLatin1String("802-11-wireless")) result.insert(QStringLiteral("wifi"), name);
    }
    return result;
}

namespace {

struct ProcStat {
    int parent = 0;
    qint64 cpuTicks = 0;
    qint64 startTicks = 0;
};

QByteArray readProcFile(const QString &path)
{
    QFile file(path);
    return file.open(QIODevice::ReadOnly) ? file.readAll() : QByteArray();
}

// Parses /proc/<pid>/stat; the command name may contain spaces and parentheses, so skip past the last one.
bool readProcStat(int pid, ProcStat &out)
{
    const QByteArray raw = readProcFile(QStringLiteral("/proc/%1/stat").arg(pid));
    const int nameEnd = raw.lastIndexOf(')');
    if (nameEnd < 0) return false;
    const QList<QByteArray> fields = raw.mid(nameEnd + 2).split(' ');
    if (fields.size() < 20) return false;
    out.parent = fields[1].toInt();
    out.cpuTicks = fields[11].toLongLong() + fields[12].toLongLong();
    out.startTicks = fields[19].toLongLong();
    return true;
}

// Private memory only: adding up full RSS would count shared pages once per process.
qint64 privateMemoryKiB(int pid)
{
    const QByteArray status = readProcFile(QStringLiteral("/proc/%1/status").arg(pid));
    const int at = status.indexOf("RssAnon:");
    if (at < 0) return 0;
    const int end = status.indexOf("kB", at);
    return status.mid(at + 8, end - at - 8).trimmed().toLongLong();
}

bool isXorgPixmap(const QIcon &icon)
{
    if (icon.isNull() || !icon.name().isEmpty()) return false;
    const QImage got = icon.pixmap(48, 48).toImage().scaled(16, 16, Qt::IgnoreAspectRatio, Qt::SmoothTransformation).convertToFormat(QImage::Format_ARGB32);
    const QImage xorgImg = QIcon::fromTheme(QStringLiteral("xorg")).pixmap(48, 48).toImage().scaled(16, 16, Qt::IgnoreAspectRatio, Qt::SmoothTransformation).convertToFormat(QImage::Format_ARGB32);
    if (got.isNull() || xorgImg.isNull() || got.size() != xorgImg.size()) return false;

    qint64 diff = 0;
    const int pixels = got.width() * got.height();
    for (int y = 0; y < got.height(); ++y) {
        const QRgb *p1 = reinterpret_cast<const QRgb *>(got.constScanLine(y));
        const QRgb *p2 = reinterpret_cast<const QRgb *>(xorgImg.constScanLine(y));
        for (int x = 0; x < got.width(); ++x) {
            diff += qAbs(qRed(p1[x]) - qRed(p2[x]))
                  + qAbs(qGreen(p1[x]) - qGreen(p2[x]))
                  + qAbs(qBlue(p1[x]) - qBlue(p2[x]))
                  + qAbs(qAlpha(p1[x]) - qAlpha(p2[x]));
        }
    }
    return diff / (pixels * 4) < 8;
}

QString iconFromDesktopFile(const QString &desktopName)
{
    const QString path = QStandardPaths::locate(QStandardPaths::ApplicationsLocation, desktopName);
    if (path.isEmpty()) return {};
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly)) return {};
    bool mainGroup = false;
    while (!file.atEnd()) {
        const QByteArray raw = file.readLine().trimmed();
        if (raw.startsWith('[')) {
            if (mainGroup) break;
            mainGroup = (raw == "[Desktop Entry]");
            continue;
        }
        if (mainGroup && raw.startsWith("Icon=")) return QString::fromUtf8(raw.mid(5));
    }
    return {};
}

bool isFallbackIconName(const QString &name)
{
    return name == QLatin1String("xorg")
        || name == QLatin1String("xwayland")
        || name == QLatin1String("wayland")
        || name == QLatin1String("application-x-executable");
}

// Extracts and resolves the canonical executable path from a .desktop Exec= value.
QString execBinaryFromLine(const QString &execLine)
{
    int i = 0;
    const int n = execLine.size();
    while (i < n) {
        while (i < n && execLine[i].isSpace()) ++i;
        if (i >= n) break;

        QString token;
        QChar quote;
        while (i < n) {
            const QChar c = execLine[i++];
            if (!quote.isNull()) {
                if (c == QLatin1Char('\\') && i < n) token += execLine[i++];
                else if (c == quote) quote = QChar();
                else token += c;
            } else if (c.isSpace()) {
                break;
            } else if (c == QLatin1Char('"') || c == QLatin1Char('\'')) {
                quote = c;
            } else if (c == QLatin1Char('\\') && i < n) {
                token += execLine[i++];
            } else {
                token += c;
            }
        }
        if (token.isEmpty()) break;
        if (token == QLatin1String("env") || token == QLatin1String("/usr/bin/env")) continue;
        if (!token.startsWith(QLatin1Char('/')) && token.contains(QLatin1Char('='))) continue;

        const QString resolved = token.startsWith(QLatin1Char('/')) ? token : QStandardPaths::findExecutable(token);
        return resolved.isEmpty() ? QString() : QFileInfo(resolved).canonicalFilePath();
    }
    return {};
}

// Maps canonical executable paths to desktop Icon= names, skipping ambiguous runners.
QHash<QString, QString> buildExeIconMap()
{
    struct Entry {
        QString icon;
        bool noDisplay = false;
    };
    QHash<QString, Entry> entries;

    const QStringList appDirs = QStandardPaths::standardLocations(QStandardPaths::ApplicationsLocation);
    for (const QString &dir : appDirs) {
        QDirIterator it(dir, {QStringLiteral("*.desktop")}, QDir::Files, QDirIterator::Subdirectories);
        while (it.hasNext()) {
            QFile file(it.next());
            if (!file.open(QIODevice::ReadOnly)) continue;

            bool mainGroup = false;
            bool skip = false;
            bool noDisplay = false;
            QString execLine;
            QString icon;
            while (!file.atEnd()) {
                const QByteArray raw = file.readLine().trimmed();
                if (raw.startsWith('[')) {
                    if (mainGroup) break;
                    mainGroup = (raw == "[Desktop Entry]");
                    continue;
                }
                if (!mainGroup || raw.startsWith('#')) continue;
                if (raw.startsWith("Type=") && raw != "Type=Application") { skip = true; break; }
                if (raw == "Hidden=true") { skip = true; break; }
                if (raw == "NoDisplay=true") noDisplay = true;
                else if (raw.startsWith("Exec=")) execLine = QString::fromUtf8(raw.mid(5));
                else if (raw.startsWith("Icon=")) icon = QString::fromUtf8(raw.mid(5));
            }
            if (skip || execLine.isEmpty() || icon.isEmpty()) continue;

            const QString exe = execBinaryFromLine(execLine);
            if (exe.isEmpty()) continue;

            auto existing = entries.find(exe);
            if (existing == entries.end()) {
                entries.insert(exe, {icon, noDisplay});
            } else if (existing->noDisplay && !noDisplay) {
                *existing = {icon, false};
            } else if (existing->noDisplay == noDisplay && existing->icon != icon) {
                existing->icon.clear();
            }
        }
    }

    QHash<QString, QString> result;
    for (auto it = entries.cbegin(); it != entries.cend(); ++it) {
        if (!it->icon.isEmpty()) result.insert(it.key(), it->icon);
    }
    return result;
}

} // namespace

// Usage of a process and all its descendants. cpuSeconds is cumulative: callers derive a load from two samples.
QVariantMap TrayModel::processInfo(int pid) const
{
    ProcStat root;
    if (pid <= 0 || !readProcStat(pid, root)) return {};

    QHash<int, ProcStat> stats;
    QMultiHash<int, int> children;
    const QStringList entries = QDir(QStringLiteral("/proc")).entryList(QDir::Dirs | QDir::NoDotAndDotDot);
    for (const QString &entry : entries) {
        bool isPid = false;
        const int id = entry.toInt(&isPid);
        ProcStat stat;
        if (!isPid || !readProcStat(id, stat)) continue;
        stats.insert(id, stat);
        children.insert(stat.parent, id);
    }

    qint64 ticks = 0;
    qint64 memoryKiB = 0;
    int count = 0;
    QList<int> pending{pid};
    while (!pending.isEmpty()) {
        const int id = pending.takeLast();
        ticks += stats.value(id).cpuTicks;
        memoryKiB += privateMemoryKiB(id);
        ++count;
        pending += children.values(id);
    }

    const double hz = sysconf(_SC_CLK_TCK);
    const double uptime = readProcFile(QStringLiteral("/proc/uptime")).split(' ').value(0).toDouble();
    const QByteArray cmdline = readProcFile(QStringLiteral("/proc/%1/cmdline").arg(pid));
    return {
        {QStringLiteral("processCount"), count},
        {QStringLiteral("memoryKiB"), memoryKiB},
        {QStringLiteral("cpuSeconds"), ticks / hz},
        {QStringLiteral("cpuCount"), int(sysconf(_SC_NPROCESSORS_ONLN))},
        {QStringLiteral("elapsedSeconds"), qMax(0.0, uptime - root.startTicks / hz)},
        {QStringLiteral("executable"), QFile::symLinkTarget(QStringLiteral("/proc/%1/exe").arg(pid))},
        {QStringLiteral("command"), QString::fromLocal8Bit(cmdline).replace(QChar(u'\0'), QLatin1Char(' ')).trimmed()},
    };
}

// Falls back to the .desktop icon of the running process when KWin only gives a generic or pixmap-only icon without a matched .desktop file.
QVariant TrayModel::resolveTaskIcon(const QVariant &decoration, int pid, const QString &launcherUrl) const
{
    if (decoration.typeId() == QMetaType::QString) {
        const QString s = decoration.toString();
        if (!s.isEmpty() && !isFallbackIconName(s)) return decoration;
    } else {
        const QIcon icon = decoration.value<QIcon>();
        const bool isFallback = icon.isNull() || isFallbackIconName(icon.name()) || isXorgPixmap(icon);
        if (!isFallback) return decoration;
    }

    if (launcherUrl.startsWith(QLatin1String("applications:"))) {
        const QString iconName = iconFromDesktopFile(launcherUrl.mid(13));
        if (!iconName.isEmpty()) return iconName;
    }

    if (pid > 0) {
        QString exe = QFileInfo(QStringLiteral("/proc/%1/exe").arg(pid)).symLinkTarget();
        if (exe.endsWith(QLatin1String(" (deleted)"))) exe.chop(10);
        if (!exe.isEmpty()) {
            const qint64 now = QDateTime::currentMSecsSinceEpoch();
            if (m_exeIconCache.isEmpty() || (!m_exeIconCache.contains(exe) && now - m_exeIconCacheMs > 30000)) {
                m_exeIconCache = buildExeIconMap();
                m_exeIconCacheMs = now;
            }
            const QString iconName = m_exeIconCache.value(exe);
            if (!iconName.isEmpty()) return iconName;
            const QString base = QFileInfo(exe).baseName();
            if (QIcon::hasThemeIcon(base)) return base;
            if (base == QLatin1String("tastenbrett")) return QStringLiteral("input-keyboard");
        }
    }

    return QStringLiteral("application-x-executable");
}

// Whether a desktop entry is an application the user can open, as opposed to a background service.
bool TrayModel::isApplication(const QString &desktopEntry) const
{
    if (desktopEntry.isEmpty() || desktopEntry.contains(QLatin1Char('/'))) return false;
    QFile file(QStandardPaths::locate(QStandardPaths::ApplicationsLocation, desktopEntry + QStringLiteral(".desktop")));
    if (!file.open(QIODevice::ReadOnly)) return false;
    bool mainGroup = false;
    while (!file.atEnd()) {
        const QByteArray line = file.readLine().trimmed();
        if (line.startsWith('[')) mainGroup = line == "[Desktop Entry]";
        else if (mainGroup && (line == "NoDisplay=true" || line == "Hidden=true")) return false;
    }
    return true;
}

void TrayModel::refreshKeyboardLayouts()
{
    QDBusInterface iface(QStringLiteral("org.kde.keyboard"),
                         QStringLiteral("/Layouts"),
                         QStringLiteral("org.kde.KeyboardLayouts"),
                         QDBusConnection::sessionBus());
    if (!iface.isValid()) return;

    QDBusReply<QList<KeyboardLayoutInfo>> listReply = iface.call(QStringLiteral("getLayoutsList"));
    if (listReply.isValid()) {
        m_keyboardLayouts.clear();
        const auto list = listReply.value();
        for (int i = 0; i < list.size(); ++i) {
            QVariantMap m;
            m.insert(QStringLiteral("index"), i);
            m.insert(QStringLiteral("code"), list[i].shortName.toUpper());
            m.insert(QStringLiteral("variant"), list[i].variantName);
            m.insert(QStringLiteral("name"), list[i].longName.isEmpty() ? list[i].shortName.toUpper() : list[i].longName);
            m_keyboardLayouts.append(m);
        }
        emit keyboardLayoutsChanged();
    }

    QDBusReply<uint> curReply = iface.call(QStringLiteral("getLayout"));
    if (curReply.isValid()) {
        m_currentLayoutIndex = static_cast<int>(curReply.value());
        emit currentLayoutChanged();
    }
}

void TrayModel::onKeyboardLayoutChanged(uint index)
{
    m_currentLayoutIndex = static_cast<int>(index);
    emit currentLayoutChanged();
}

void TrayModel::setKeyboardLayout(int index)
{
    QDBusMessage msg = QDBusMessage::createMethodCall(
        QStringLiteral("org.kde.keyboard"),
        QStringLiteral("/Layouts"),
        QStringLiteral("org.kde.KeyboardLayouts"),
        QStringLiteral("setLayout"));
    msg << static_cast<uint>(index);
    QDBusConnection::sessionBus().asyncCall(msg);
    m_currentLayoutIndex = index;
    emit currentLayoutChanged();
}

QString TrayModel::currentLayoutCode() const
{
    if (m_currentLayoutIndex >= 0 && m_currentLayoutIndex < m_keyboardLayouts.size()) {
        return m_keyboardLayouts.at(m_currentLayoutIndex).toMap().value(QStringLiteral("code")).toString();
    }
    return QStringLiteral("FR");
}

int TrayModel::phoneBattery(const QString &deviceId) const
{
    if (deviceId.isEmpty()) return -1;
    QDBusInterface iface(QStringLiteral("org.kde.kdeconnect"),
                         QStringLiteral("/modules/kdeconnect/devices/") + deviceId + QStringLiteral("/battery"),
                         QStringLiteral("org.kde.kdeconnect.device.battery"),
                         QDBusConnection::sessionBus());
    if (!iface.isValid()) return -1;
    return iface.property("charge").toInt();
}

bool TrayModel::phoneCharging(const QString &deviceId) const
{
    if (deviceId.isEmpty()) return false;
    QDBusInterface iface(QStringLiteral("org.kde.kdeconnect"),
                         QStringLiteral("/modules/kdeconnect/devices/") + deviceId + QStringLiteral("/battery"),
                         QStringLiteral("org.kde.kdeconnect.device.battery"),
                         QDBusConnection::sessionBus());
    if (!iface.isValid()) return false;
    return iface.property("isCharging").toBool();
}

QString TrayModel::formatFileOpenedTime(const QString &urlOrPath) const
{
    if (urlOrPath.isEmpty()) return QStringLiteral("Opened recently");
    QString localPath = urlOrPath;
    if (urlOrPath.startsWith(QStringLiteral("file://"))) {
        localPath = QUrl(urlOrPath).toLocalFile();
    }
    QFileInfo fi(localPath);
    if (!fi.exists()) return QStringLiteral("Opened recently");
    QDateTime dt = fi.lastRead().isValid() ? fi.lastRead() : fi.lastModified();
    if (!dt.isValid()) return QStringLiteral("Opened recently");
    if (dt.date() == QDate::currentDate()) {
        return QStringLiteral("Opened by you - ") + dt.toString(QStringLiteral("HH:mm"));
    }
    return QStringLiteral("Ouvert par vous - ") + dt.toString(QStringLiteral("dd/MM HH:mm"));
}

static QString resolveWallpaperFilePath(const QString &raw)
{
    QString path = raw.trimmed();
    if (path.startsWith(QStringLiteral("file://"))) {
        path = QUrl(path).toLocalFile();
    }
    if (path.isEmpty()) {
        const QString nextDefault = QStringLiteral("/usr/share/wallpapers/Next/contents/images/1920x1080.jpg");
        if (QFileInfo::exists(nextDefault)) return nextDefault;
        return QString();
    }
    QFileInfo fi(path);
    if (fi.isFile()) return path;
    if (fi.isDir()) {
        QDir imgDir(path + QStringLiteral("/contents/images"));
        if (!imgDir.exists()) imgDir.setPath(path);
        const QStringList imgs = imgDir.entryList({QStringLiteral("*.jpg"), QStringLiteral("*.jpeg"), QStringLiteral("*.png"), QStringLiteral("*.webp")}, QDir::Files);
        for (const QString &name : imgs) {
            if (name.contains(QStringLiteral("1920")) || name.contains(QStringLiteral("2560"))) {
                return imgDir.filePath(name);
            }
        }
        if (!imgs.isEmpty()) return imgDir.filePath(imgs.first());
    }
    return QString();
}

void TrayModel::refreshAccentColor()
{
    int targetHue = -1;

    const QString cfgDir = QStandardPaths::writableLocation(QStandardPaths::ConfigLocation);
    {
        QFile kg(cfgDir + QStringLiteral("/kdeglobals"));
        if (kg.open(QIODevice::ReadOnly | QIODevice::Text)) {
            bool inGeneral = false;
            while (!kg.atEnd()) {
                const QString line = QString::fromUtf8(kg.readLine()).trimmed();
                if (line.startsWith(QLatin1Char('['))) {
                    inGeneral = (line == QLatin1String("[General]"));
                } else if (inGeneral && line.startsWith(QStringLiteral("AccentColor="))) {
                    const QStringList rgb = line.mid(12).trimmed().split(QLatin1Char(','));
                    if (rgb.size() >= 3) {
                        QColor c(rgb[0].trimmed().toInt(), rgb[1].trimmed().toInt(), rgb[2].trimmed().toInt());
                        if (c.isValid() && c.hslSaturation() > 25) {
                            targetHue = c.hslHue();
                        }
                    }
                    break;
                }
            }
        }
    }

    if (targetHue < 0) {
        QString rawImage;
        QFile f(cfgDir + QStringLiteral("/plasma-org.kde.plasma.desktop-appletsrc"));
        if (f.open(QIODevice::ReadOnly | QIODevice::Text)) {
            while (!f.atEnd()) {
                const QString line = QString::fromUtf8(f.readLine()).trimmed();
                if (line.startsWith(QStringLiteral("Image="))) {
                    rawImage = line.mid(6);
                    if (!rawImage.isEmpty()) break;
                }
            }
        }
        const QString imgPath = resolveWallpaperFilePath(rawImage);
        if (!imgPath.isEmpty()) {
            QImage img(imgPath);
            if (!img.isNull()) {
                QImage small = img.scaled(32, 32, Qt::IgnoreAspectRatio, Qt::SmoothTransformation);
                double bins[36] = {};
                for (int y = 0; y < small.height(); ++y) {
                    for (int x = 0; x < small.width(); ++x) {
                        const QColor px = small.pixelColor(x, y);
                        const int h = px.hslHue();
                        const int s = px.hslSaturation();
                        const int l = px.lightness();
                        if (h >= 0 && s > 35 && l > 28 && l < 230) {
                            const int bin = (h / 10) % 36;
                            bins[bin] += (s / 255.0);
                        }
                    }
                }
                int bestBin = -1;
                double bestScore = 0.0;
                for (int b = 0; b < 36; ++b) {
                    if (bins[b] > bestScore) {
                        bestScore = bins[b];
                        bestBin = b;
                    }
                }
                if (bestBin >= 0) {
                    targetHue = bestBin * 10 + 5;
                }
            }
        }
    }

    QColor newAccent(QStringLiteral("#A8C7FA"));
    QColor newText(QStringLiteral("#041E49"));
    QColor newPrimary(QStringLiteral("#0B57D0"));

    if (targetHue >= 0) {
        // Keep ChromeOS blue exact if hue is already in the standard ChromeOS blue band (210-225)
        if (targetHue < 210 || targetHue > 225) {
            newAccent = QColor::fromHsl(targetHue, 215, 209);
            newText = QColor::fromHsl(targetHue, 220, 38);
            newPrimary = QColor::fromHsl(targetHue, 225, 110);
        }
    }

    if (newAccent != m_accentColor || newText != m_accentTextColor || newPrimary != m_accentPrimaryColor) {
        m_accentColor = newAccent;
        m_accentTextColor = newText;
        m_accentPrimaryColor = newPrimary;
        emit accentColorChanged();
    }
}

// Registers and activates a global shortcut. A key chosen by the user in System Settings wins over ours.
void TrayModel::registerShortcut(const QStringList &actionId, const QList<int> &keys)
{
    const auto call = [](const QString &method, const QVariantList &arguments) {
        QDBusMessage msg = QDBusMessage::createMethodCall(
            QStringLiteral("org.kde.kglobalaccel"), QStringLiteral("/kglobalaccel"), QStringLiteral("org.kde.KGlobalAccel"), method);
        msg.setArguments(arguments);
        QDBusConnection::sessionBus().asyncCall(msg);
    };
    // Flags of KGlobalAccelD::SetShortcutFlag. Without setPresent, the key is recorded but never grabbed.
    constexpr uint setPresent = 2;
    constexpr uint isDefault = 8;
    const QVariant list = QVariant::fromValue(keys);
    call(QStringLiteral("doRegister"), {actionId});
    call(QStringLiteral("setShortcut"), {actionId, list, isDefault});
    call(QStringLiteral("setShortcut"), {actionId, list, setPresent});
}

void TrayModel::enableTaskShortcuts()
{
    if (m_taskShortcutsEnabled) return;
    m_taskShortcutsEnabled = true;

    auto bus = QDBusConnection::sessionBus();

    // The number row of French keyboards, without Shift
    static const Qt::Key frenchKeys[9] = {Qt::Key_Ampersand, Qt::Key_Eacute, Qt::Key_QuoteDbl, Qt::Key_Apostrophe, Qt::Key_ParenLeft,
                                          Qt::Key_Minus, Qt::Key_Egrave, Qt::Key_Underscore, Qt::Key_Ccedilla};
    const QSettings keyboard(QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation) + QStringLiteral("/kxkbrc"),
                             QSettings::IniFormat);
    const QStringList layouts = keyboard.value(QStringLiteral("Layout/LayoutList")).toStringList(); // QSettings splits at commas
    const bool frenchNumberRow = layouts.contains(QStringLiteral("fr"));

    for (int i = 0; i < 9; ++i) {
        const QString shortcutUnique = QStringLiteral("kromish-task-%1").arg(i + 1);
        const QString shortcutFriendly = QStringLiteral("Start a new instance of the app at position %1").arg(i + 1);
        const QStringList actionId = {
            QStringLiteral("kromish_tasks"),
            shortcutUnique,
            QStringLiteral("Kromish Taskbar"),
            shortcutFriendly
        };

        // Meta and the number row. KDE does not translate Meta+1 into Meta+& on a French keyboard, where
        // the digits need Shift: those keys are added as a second shortcut, only there, as on other
        // layouts they belong to other actions (Meta+- zooms out). Keys chosen in System Settings are kept.
        QList<int> keys{QKeyCombination(Qt::MetaModifier, Qt::Key(Qt::Key_1 + i)).toCombined()};
        if (frenchNumberRow) keys.append(QKeyCombination(Qt::MetaModifier, frenchKeys[i]).toCombined());
        registerShortcut(actionId, keys);
    }

    bus.connect(QStringLiteral("org.kde.kglobalaccel"),
                QStringLiteral("/component/kromish_tasks"),
                QStringLiteral("org.kde.kglobalaccel.Component"),
                QStringLiteral("globalShortcutPressed"),
                this,
                SLOT(onGlobalShortcutPressed(QString,QString,qlonglong)));

    bus.connect(QStringLiteral("org.kde.kglobalaccel"),
                QStringLiteral("/component/plasmashell"),
                QStringLiteral("org.kde.kglobalaccel.Component"),
                QStringLiteral("globalShortcutPressed"),
                this,
                SLOT(onGlobalShortcutPressed(QString,QString,qlonglong)));
}

// Takes over Plasma's own "Show Clipboard Items" action (Meta+V by default). The stock clipboard
// widget registers it, so it goes dead once that widget is gone. Keeping the same identifier keeps
// the key the user may have chosen in System Settings.
void TrayModel::enableClipboardShortcut()
{
    if (m_clipboardShortcutEnabled) return;
    m_clipboardShortcutEnabled = true;

    const QStringList actionId = {
        QStringLiteral("plasmashell"),
        QStringLiteral("show-on-mouse-pos"),
        QStringLiteral("plasmashell"),
        QStringLiteral("Show Clipboard Items at Mouse Position")
    };
    registerShortcut(actionId, {QKeyCombination(Qt::MetaModifier, Qt::Key_V).toCombined()});

    auto bus = QDBusConnection::sessionBus();
    bus.connect(QStringLiteral("org.kde.kglobalaccel"),
                QStringLiteral("/component/plasmashell"),
                QStringLiteral("org.kde.kglobalaccel.Component"),
                QStringLiteral("globalShortcutPressed"),
                this,
                SLOT(onGlobalShortcutPressed(QString,QString,qlonglong)));
}

void TrayModel::enableStatusShortcuts()
{
    if (m_statusShortcutsEnabled) return;
    m_statusShortcutsEnabled = true;

    // Keys of ChromeOS where Plasma leaves them free; do not disturb has none by default
    const auto alt = [](Qt::Key key) { return QKeyCombination(Qt::AltModifier | Qt::ShiftModifier, key).toCombined(); };
    const struct {
        const char *name;
        const char *label;
        QList<int> keys;
    } actions[] = {
        {"quick-settings", "Open the quick settings", {alt(Qt::Key_S)}},
        {"notifications", "Open the notifications", {alt(Qt::Key_N)}},
        {"calendar", "Open the calendar", {alt(Qt::Key_C)}},
        {"characters", "Search emojis and characters", {QKeyCombination(Qt::MetaModifier | Qt::ShiftModifier, Qt::Key_Space).toCombined()}},
        {"do-not-disturb", "Turn do not disturb on or off", {}},
    };
    for (const auto &action : actions) {
        registerShortcut({QStringLiteral("kromish_status"), QString::fromLatin1(action.name), QStringLiteral("Kromish Status Area"),
                          QString::fromLatin1(action.label)},
                         action.keys);
    }

    QDBusConnection::sessionBus().connect(QStringLiteral("org.kde.kglobalaccel"),
                                          QStringLiteral("/component/kromish_status"),
                                          QStringLiteral("org.kde.kglobalaccel.Component"),
                                          QStringLiteral("globalShortcutPressed"),
                                          this,
                                          SLOT(onGlobalShortcutPressed(QString,QString,qlonglong)));
}

void TrayModel::enableDictationShortcut()
{
    if (m_dictationShortcutEnabled) return;
    m_dictationShortcutEnabled = true;

    // Meta+D, as on ChromeOS (Search+D), where it is free: KDE gives it to "Peek at Desktop" by
    // default, and the shortcut service leaves a key to the action that already holds it. Nothing is
    // taken from anybody: Alt+Shift+D, as the other keys of Kromish, works everywhere, and the
    // settings of the widget offer to move Meta+D (DictationShortcut).
    registerShortcut(DictationShortcut::actionId(), {DictationShortcut::preferredKey(), DictationShortcut::fallbackKey()});

    QDBusConnection::sessionBus().connect(QStringLiteral("org.kde.kglobalaccel"),
                                          QStringLiteral("/component/kromish_dictation"),
                                          QStringLiteral("org.kde.kglobalaccel.Component"),
                                          QStringLiteral("globalShortcutPressed"),
                                          this,
                                          SLOT(onGlobalShortcutPressed(QString,QString,qlonglong)));
}

void TrayModel::enableActivityShortcuts()
{
    if (m_activityShortcutsEnabled) return;
    m_activityShortcutsEnabled = true;

    const auto accel = [](const QString &method, const QVariantList &arguments) {
        QDBusMessage msg = QDBusMessage::createMethodCall(
            QStringLiteral("org.kde.kglobalaccel"), QStringLiteral("/kglobalaccel"), QStringLiteral("org.kde.KGlobalAccel"), method);
        msg.setArguments(arguments);
        return QDBusConnection::sessionBus().asyncCall(msg);
    };

    const auto bindDefault = [this, accel](const QStringList &actionId, int key) {
        auto *w = new QDBusPendingCallWatcher(accel(QStringLiteral("action"), {key}), this);
        connect(w, &QDBusPendingCallWatcher::finished, this, [this, accel, actionId, key](QDBusPendingCallWatcher *watcher) {
            watcher->deleteLater();
            const QDBusPendingReply<QStringList> holderReply = *watcher;
            const QStringList holder = holderReply.isError() ? QStringList() : holderReply.value();
            const bool heldByPlasma = holder.size() == 4
                && holder.at(0) == QLatin1String("plasmashell")
                && (holder.at(1) == QLatin1String("next activity") || holder.at(1) == QLatin1String("manage activities"));

            const auto doRegister = [this, accel, actionId, key]() {
                constexpr uint setPresent = 2;
                constexpr uint isDefault = 8;
                const QVariant list = QVariant::fromValue(QList<int>{key});
                auto *rw = new QDBusPendingCallWatcher(accel(QStringLiteral("doRegister"), {actionId}), this);
                connect(rw, &QDBusPendingCallWatcher::finished, this, [this, accel, actionId, list](QDBusPendingCallWatcher *r) {
                    r->deleteLater();
                    auto *dw = new QDBusPendingCallWatcher(accel(QStringLiteral("setShortcut"), {actionId, list, isDefault}), this);
                    connect(dw, &QDBusPendingCallWatcher::finished, this, [this, accel, actionId, list](QDBusPendingCallWatcher *d) {
                        d->deleteLater();
                        accel(QStringLiteral("setShortcut"), {actionId, list, setPresent});
                    });
                });
            };

            if (!heldByPlasma) {
                doRegister();
                return;
            }
            // Release Meta+A / Meta+Q from Plasma's built-in activity actions so Kromish handles them.
            auto *sw = new QDBusPendingCallWatcher(accel(QStringLiteral("shortcut"), {holder}), this);
            connect(sw, &QDBusPendingCallWatcher::finished, this, [this, accel, holder, key, doRegister](QDBusPendingCallWatcher *s) {
                s->deleteLater();
                const QDBusPendingReply<QList<int>> keysReply = *s;
                QList<int> keys = keysReply.isError() ? QList<int>() : keysReply.value();
                keys.removeAll(key);
                auto *fw = new QDBusPendingCallWatcher(accel(QStringLiteral("setForeignShortcut"), {holder, QVariant::fromValue(keys)}), this);
                connect(fw, &QDBusPendingCallWatcher::finished, this, [doRegister](QDBusPendingCallWatcher *f) {
                    f->deleteLater();
                    doRegister();
                });
            });
        });
    };

    const QStringList toggleAction = {
        QStringLiteral("kromish_activities"),
        QStringLiteral("kromish-activity-toggle"),
        QStringLiteral("Kromish Activities"),
        QStringLiteral("Switch to the previous activity")
    };
    bindDefault(toggleAction, QKeyCombination(Qt::MetaModifier, Qt::Key_A).toCombined());

    const QStringList openAction = {
        QStringLiteral("kromish_activities"),
        QStringLiteral("kromish-activity-switcher"),
        QStringLiteral("Kromish Activities"),
        QStringLiteral("Open the activity switcher")
    };
    bindDefault(openAction, QKeyCombination(Qt::MetaModifier, Qt::Key_Q).toCombined());

    auto bus = QDBusConnection::sessionBus();
    bus.connect(QStringLiteral("org.kde.kglobalaccel"),
                QStringLiteral("/component/kromish_activities"),
                QStringLiteral("org.kde.kglobalaccel.Component"),
                QStringLiteral("globalShortcutPressed"),
                this,
                SLOT(onGlobalShortcutPressed(QString,QString,qlonglong)));
}

void TrayModel::onGlobalShortcutPressed(const QString &componentUnique, const QString &shortcutUnique, qlonglong /*timestamp*/)
{
    if (m_clipboardShortcutEnabled && componentUnique == QLatin1String("plasmashell")
        && shortcutUnique == QLatin1String("show-on-mouse-pos")) {
        emit clipboardShortcutTriggered();
        return;
    }

    if (m_statusShortcutsEnabled && componentUnique == QLatin1String("kromish_status")) {
        emit statusShortcutTriggered(shortcutUnique);
        return;
    }

    if (m_dictationShortcutEnabled && componentUnique == QLatin1String("kromish_dictation")) {
        emit dictationShortcutTriggered();
        return;
    }

    if (m_activityShortcutsEnabled && componentUnique == QLatin1String("kromish_activities")) {
        if (shortcutUnique == QLatin1String("kromish-activity-toggle")) {
            emit activitySwitchPreviousTriggered();
        } else if (shortcutUnique == QLatin1String("kromish-activity-switcher")) {
            emit activitySwitcherOpenTriggered();
        }
        return;
    }

    int idx = -1;
    if (componentUnique == QLatin1String("kromish_tasks") && shortcutUnique.startsWith(QStringLiteral("kromish-task-"))) {
        bool ok = false;
        const int n = shortcutUnique.mid(13).toInt(&ok);
        if (ok && n >= 1 && n <= 10) idx = n - 1;
    } else if (componentUnique == QLatin1String("plasmashell") && shortcutUnique.startsWith(QStringLiteral("activate task manager entry "))) {
        bool ok = false;
        const int n = shortcutUnique.mid(28).toInt(&ok);
        if (ok && n >= 1 && n <= 10) idx = n - 1;
    }
    if (idx >= 0) {
        emit taskShortcutTriggered(idx);
    }
}
