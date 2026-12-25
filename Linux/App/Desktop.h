#pragma once
#include <QDBusAbstractAdaptor>
#include <QDBusObjectPath>
#include <QElapsedTimer>
#include <QStringList>
#include <QVariantMap>
#include "Window.h"

/// Tells the desktop what plays, in its own language for that (MPRIS): GNOME shows it under the clock and on the lock screen, and
/// the keyboard's music keys come in here.
class Desktop : public QObject {
    Q_OBJECT
public:
    Desktop(Vela *vela, Pictures &pictures, const QString &name);

    QVariantMap song;
    QString status = "Stopped";
    double volume = 1;
    bool hasSong() const { return !id.isEmpty(); }
    /// Microseconds, as the desktop counts.
    qint64 position() const;
    void seek(qint64 to);
    void play();
    void pause();
    void raise();

signals:
    void moved(qint64 position);

private:
    void hear(const QVariantMap &message);
    void showCover();
    void changed(const QStringList &names);

    Pictures &pictures;
    QString id, folder;
    double told = 0, length = 0;
    bool runs = false;
    QElapsedTimer since;
};

class DesktopApp : public QDBusAbstractAdaptor {
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "org.mpris.MediaPlayer2")
    Q_PROPERTY(bool CanQuit READ yes)
    Q_PROPERTY(bool CanRaise READ yes)
    Q_PROPERTY(bool HasTrackList READ no)
    Q_PROPERTY(QString Identity READ identity)
    Q_PROPERTY(QString DesktopEntry READ entry)
    Q_PROPERTY(QStringList SupportedUriSchemes READ none)
    Q_PROPERTY(QStringList SupportedMimeTypes READ none)
public:
    explicit DesktopApp(Desktop *desktop) : QDBusAbstractAdaptor(desktop), desktop(desktop) {}
    bool yes() const { return true; }
    bool no() const { return false; }
    QString identity() const { return QGuiApplication::applicationDisplayName(); }
    QString entry() const { return QGuiApplication::desktopFileName(); }
    QStringList none() const { return {}; }
public slots:
    void Raise() { desktop->raise(); }
    void Quit() { QGuiApplication::quit(); }

private:
    Desktop *desktop;
};

class DesktopPlayer : public QDBusAbstractAdaptor {
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "org.mpris.MediaPlayer2.Player")
    Q_PROPERTY(QString PlaybackStatus READ status)
    Q_PROPERTY(double Rate READ one WRITE setRate)
    Q_PROPERTY(double MinimumRate READ one)
    Q_PROPERTY(double MaximumRate READ one)
    Q_PROPERTY(QVariantMap Metadata READ metadata)
    Q_PROPERTY(double Volume READ volume WRITE setVolume)
    Q_PROPERTY(qlonglong Position READ position)
    Q_PROPERTY(bool CanGoNext READ hasSong)
    Q_PROPERTY(bool CanGoPrevious READ hasSong)
    Q_PROPERTY(bool CanPlay READ hasSong)
    Q_PROPERTY(bool CanPause READ hasSong)
    Q_PROPERTY(bool CanSeek READ hasSong)
    Q_PROPERTY(bool CanControl READ yes)
public:
    explicit DesktopPlayer(Desktop *desktop) : QDBusAbstractAdaptor(desktop), desktop(desktop) { connect(desktop, &Desktop::moved, this, &DesktopPlayer::Seeked); }
    QString status() const { return desktop->status; }
    double one() const { return 1; }
    void setRate(double) {}
    QVariantMap metadata() const { return desktop->song; }
    double volume() const { return desktop->volume; }
    void setVolume(double level) { vela_volume(qBound(0.0, level, 1.0)); }
    qlonglong position() const { return desktop->position(); }
    bool hasSong() const { return desktop->hasSong(); }
    bool yes() const { return true; }
public slots:
    void Next() { vela_next(); }
    void Previous() { vela_previous(); }
    void Play() { desktop->play(); }
    void Pause() { desktop->pause(); }
    void PlayPause() { desktop->status == "Playing" ? desktop->pause() : desktop->play(); }
    /// There is no "stopped" in Vela.
    void Stop() { desktop->pause(); }
    void Seek(qlonglong by) { desktop->seek(desktop->position() + by); }
    void SetPosition(const QDBusObjectPath &track, qlonglong to)
    {
        if (track == desktop->song.value("mpris:trackid").value<QDBusObjectPath>()) desktop->seek(to);
    }
    void OpenUri(const QString &) {}
signals:
    void Seeked(qlonglong Position);

private:
    Desktop *desktop;
};
