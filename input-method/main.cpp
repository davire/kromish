// SPDX-License-Identifier: GPL-3.0-or-later
//
// kromish-input-method: the input method of Kromish, started by KWin (zwp_input_method_v1).
//
// It writes the dictation into the text field that has the keyboard, as an input method does:
// the words the engine may still change show in the field as text being composed (underlined,
// replaced at will), and only the final sentence is written. Nothing is pasted, nothing goes
// through the clipboard, and the keyboard layout does not matter.
//
// It does nothing else: it does not take the keyboard, so typing works as without it. It tells
// the dictation daemon, at each change of focus, whether the field accepts text; the daemon
// pastes as before when it does not (an XWayland window, an application without text-input).

#include <QCoreApplication>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLocalSocket>
#include <QSocketNotifier>
#include <QStandardPaths>
#include <QTimer>

#include <cstring>
#include <unistd.h>
#include <wayland-client.h>

#include "input-method-unstable-v1-client-protocol.h"

namespace
{

QString socketPath()
{
    const QString runtime = qEnvironmentVariable("XDG_RUNTIME_DIR");
    if (!runtime.isEmpty()) return runtime + QStringLiteral("/kromish-dictation.sock");
    return QStringLiteral("/tmp/kromish-dictation-%1.sock").arg(getuid());
}

class InputMethod : public QObject
{
public:
    explicit InputMethod(wl_display *display)
        : m_display(display)
    {
        m_registry = wl_display_get_registry(m_display);
        wl_registry_add_listener(m_registry, &registryListener, this);
        wl_display_roundtrip(m_display);
        if (!m_inputMethod) {
            qCritical("The compositor offers no zwp_input_method_v1: this program is meant to be started by KWin");
            ::exit(1);
        }

        auto *notifier = new QSocketNotifier(wl_display_get_fd(m_display), QSocketNotifier::Read, this);
        connect(notifier, &QSocketNotifier::activated, this, [this]() {
            if (wl_display_dispatch(m_display) == -1) QCoreApplication::exit(1); // KWin went away
        });
        // Requests made from Qt's side go out at once
        connect(QCoreApplication::eventDispatcher(), &QAbstractEventDispatcher::aboutToBlock, this, [this]() {
            wl_display_flush(m_display);
        });

        connect(&m_daemon, &QLocalSocket::connected, this, &InputMethod::reportFocus);
        connect(&m_daemon, &QLocalSocket::readyRead, this, &InputMethod::readDaemon);
        connect(&m_daemon, &QLocalSocket::disconnected, this, [this]() { m_retry.start(); });
        connect(&m_daemon, &QLocalSocket::errorOccurred, this, [this]() { m_retry.start(); });
        // The daemon may start later, or restart: look for it again every two seconds
        m_retry.setInterval(2000);
        m_retry.setSingleShot(true);
        connect(&m_retry, &QTimer::timeout, this, &InputMethod::connectDaemon);
        connectDaemon();
    }

private:
    void connectDaemon()
    {
        if (m_daemon.state() != QLocalSocket::UnconnectedState) m_daemon.abort();
        m_daemon.connectToServer(socketPath());
    }

    void reportFocus()
    {
        if (m_daemon.state() != QLocalSocket::ConnectedState) return;
        QJsonObject message{{QStringLiteral("cmd"), QStringLiteral("input_method")}, {QStringLiteral("active"), m_context != nullptr}};
        m_daemon.write(QJsonDocument(message).toJson(QJsonDocument::Compact) + '\n');
    }

    void readDaemon()
    {
        while (m_daemon.canReadLine()) {
            const QJsonObject message = QJsonDocument::fromJson(m_daemon.readLine()).object();
            const QString event = message.value(QStringLiteral("event")).toString();
            const QByteArray text = message.value(QStringLiteral("text")).toString().toUtf8();
            if (!m_context) continue;
            if (event == QLatin1String("im_preedit")) {
                // The cursor after the words; nothing is written if the field loses the focus
                if (!text.isEmpty()) {
                    constexpr uint32_t underline = 5; // preedit_style of text-input-unstable-v1
                    zwp_input_method_context_v1_preedit_styling(m_context, 0, text.size(), underline);
                }
                zwp_input_method_context_v1_preedit_cursor(m_context, text.size());
                zwp_input_method_context_v1_preedit_string(m_context, m_serial, text.constData(), "");
            } else if (event == QLatin1String("im_commit")) {
                zwp_input_method_context_v1_commit_string(m_context, m_serial, text.constData());
            }
        }
        wl_display_flush(m_display);
    }

    void activate(zwp_input_method_context_v1 *context)
    {
        if (m_context) zwp_input_method_context_v1_destroy(m_context);
        m_context = context;
        m_serial = 0;
        zwp_input_method_context_v1_add_listener(m_context, &contextListener, this);
        reportFocus();
    }

    void deactivate(zwp_input_method_context_v1 *context)
    {
        if (context != m_context) return;
        zwp_input_method_context_v1_destroy(m_context);
        m_context = nullptr;
        reportFocus();
    }

    // --- Wayland listeners ---

    static void global(void *data, wl_registry *registry, uint32_t name, const char *interface, uint32_t)
    {
        auto *self = static_cast<InputMethod *>(data);
        if (std::strcmp(interface, zwp_input_method_v1_interface.name) == 0) {
            self->m_inputMethod = static_cast<zwp_input_method_v1 *>(wl_registry_bind(registry, name, &zwp_input_method_v1_interface, 1));
            zwp_input_method_v1_add_listener(self->m_inputMethod, &inputMethodListener, self);
        }
    }
    static void globalRemove(void *, wl_registry *, uint32_t) { }
    static constexpr wl_registry_listener registryListener{global, globalRemove};

    static void onActivate(void *data, zwp_input_method_v1 *, zwp_input_method_context_v1 *context)
    {
        static_cast<InputMethod *>(data)->activate(context);
    }
    static void onDeactivate(void *data, zwp_input_method_v1 *, zwp_input_method_context_v1 *context)
    {
        static_cast<InputMethod *>(data)->deactivate(context);
    }
    static constexpr zwp_input_method_v1_listener inputMethodListener{onActivate, onDeactivate};

    static void surroundingText(void *, zwp_input_method_context_v1 *, const char *, uint32_t, uint32_t) { }
    static void reset(void *, zwp_input_method_context_v1 *) { }
    static void contentType(void *, zwp_input_method_context_v1 *, uint32_t, uint32_t) { }
    static void invokeAction(void *, zwp_input_method_context_v1 *, uint32_t, uint32_t) { }
    static void commitState(void *data, zwp_input_method_context_v1 *, uint32_t serial)
    {
        static_cast<InputMethod *>(data)->m_serial = serial; // what the field expects with the next text
    }
    static void preferredLanguage(void *, zwp_input_method_context_v1 *, const char *) { }
    static constexpr zwp_input_method_context_v1_listener contextListener{
        surroundingText, reset, contentType, invokeAction, commitState, preferredLanguage};

    wl_display *m_display = nullptr;
    wl_registry *m_registry = nullptr;
    zwp_input_method_v1 *m_inputMethod = nullptr;
    zwp_input_method_context_v1 *m_context = nullptr;
    uint32_t m_serial = 0;
    QLocalSocket m_daemon;
    QTimer m_retry;
};

}

int main(int argc, char **argv)
{
    QCoreApplication app(argc, argv);
    app.setApplicationName(QStringLiteral("kromish-input-method"));

    // KWin hands over its connection in WAYLAND_SOCKET
    wl_display *display = wl_display_connect(nullptr);
    if (!display) {
        qCritical("No Wayland connection: this program is meant to be started by KWin as its input method");
        return 1;
    }
    InputMethod inputMethod(display);
    return app.exec();
}
