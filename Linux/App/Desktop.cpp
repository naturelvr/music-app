#include "Desktop.h"

#include <QDBusConnection>
#include <QDBusMessage>
#include <QDir>
#include <QStandardPaths>
#include <QUrl>
#include <QWindow>

static constexpr double second = 1'000'000;

Desktop::Desktop(Vela *vela, Pictures &pictures, const QString &name) : pictures(pictures)
{
    // The desktop reads the cover from a file.
    folder = QStandardPaths::writableLocation(QStandardPaths::GenericCacheLocation) + "/" + QGuiApplication::applicationName() + "/playing";
    QDir(folder).removeRecursively();
    new DesktopApp(this);
    new DesktopPlayer(this);
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.registerObject("/org/mpris/MediaPlayer2", this) || !bus.registerService("org.mpris.MediaPlayer2." + name))
        qWarning("The desktop's music controls aren't there");
    connect(vela, &Vela::message, this, &Desktop::hear);
}

void Desktop::hear(const QVariantMap &m)
{
    const QString type = m["type"].toString();
    if (type == "song") {
        id = m["id"].toString();
        length = 0;
        song.clear();
        if (hasSong()) {
            // A song's ID can have a "-", which isn't allowed here.
            song["mpris:trackid"] = QVariant::fromValue(QDBusObjectPath("/io/github/naturelvr/Vela/" + QString::fromLatin1(id.toUtf8().toHex())));
            song["xesam:title"] = m["title"];
            song["xesam:artist"] = QStringList{m["artist"].toString()};
        } else {
            status = "Stopped";
        }
        // A song that is played again has its cover already.
        showCover();
        changed({"Metadata", "PlaybackStatus", "CanGoNext", "CanGoPrevious", "CanPlay", "CanPause", "CanSeek"});
    } else if (type == "cover") {
        if (m["id"].toString() != id) return;
        showCover();
        changed({"Metadata"});
    } else if (type == "state") {
        const QString now = !hasSong() ? "Stopped" : m["playing"].toBool() ? "Playing" : "Paused";
        if (now == status) return;
        status = now;
        changed({"PlaybackStatus"});
    } else if (type == "clock") {
        const qint64 expected = position();
        told = m["position"].toDouble();
        runs = m["runs"].toBool();
        since.start();
        if (const double now = m["length"].toDouble(); hasSong() && now != length) {
            length = now;
            song["mpris:length"] = qlonglong(length * second);
            changed({"Metadata"});
        }
        if (qAbs(position() - expected) > second) emit moved(position());
    } else if (type == "volume") {
        volume = m["muted"].toBool() ? 0 : m["level"].toDouble();
        changed({"Volume"});
    }
}

void Desktop::showCover()
{
    const QImage image = hasSong() ? pictures.named("cover-" + id) : QImage();
    if (image.isNull()) return;
    const QString file = folder + "/" + id + ".jpg";
    if (!QFile::exists(file)) {
        // Only the song that plays.
        QDir(folder).removeRecursively();
        QDir().mkpath(folder);
        if (!image.save(file, "JPEG", 90)) return;
    }
    song["mpris:artUrl"] = QUrl::fromLocalFile(file).toString();
}

void Desktop::changed(const QStringList &names)
{
    const auto *player = findChild<DesktopPlayer *>();
    QVariantMap values;
    for (const QString &name : names) values[name] = player->property(name.toLatin1().constData());
    QDBusMessage message = QDBusMessage::createSignal("/org/mpris/MediaPlayer2", "org.freedesktop.DBus.Properties", "PropertiesChanged");
    message << "org.mpris.MediaPlayer2.Player" << values << QStringList();
    QDBusConnection::sessionBus().send(message);
}

qint64 Desktop::position() const
{
    const double now = told + (runs && since.isValid() ? since.elapsed() / 1000.0 : 0);
    return qint64((length > 0 ? qMin(now, length) : now) * second);
}

void Desktop::seek(qint64 to)
{
    if (!hasSong()) return;
    // Beyond the end is the next song, by MPRIS's rule.
    if (length > 0 && to > length * second) return vela_next();
    vela_seek(qMax<qint64>(0, to) / second);
}

void Desktop::play()
{
    if (hasSong() && status != "Playing") vela_toggle();
}

void Desktop::pause()
{
    if (status == "Playing") vela_toggle();
}

void Desktop::raise()
{
    for (QWindow *window : QGuiApplication::topLevelWindows()) {
        if (!window->isVisible()) continue;
        window->raise();
        window->requestActivate();
    }
}
