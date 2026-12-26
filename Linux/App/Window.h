#pragma once
#include <QClipboard>
#include <QGuiApplication>
#include <QHash>
#include <QImage>
#include <QMutex>
#include <QNetworkAccessManager>
#include <QObject>
#include <QQmlNetworkAccessManagerFactory>
#include <QQuickImageProvider>
#include <QStringList>
#include <QVariantMap>
#include "VelaCore.h"

/// The covers Swift hands over, for `image://vela/<name>`. Used from several threads.
class Pictures {
public:
    void keep(const QString &name, QImage image);
    QImage named(const QString &name) const;

private:
    mutable QMutex lock;
    QHash<QString, QImage> images;
    QStringList order;
};

class PictureProvider : public QQuickImageProvider {
public:
    explicit PictureProvider(Pictures &pictures) : QQuickImageProvider(Image), pictures(pictures) {}
    QImage requestImage(const QString &id, QSize *size, const QSize &) override;

private:
    Pictures &pictures;
};

/// Covers from the internet are kept on the disk, in `~/.cache/vela/covers` (`Storage` in Swift sizes and empties it).
class Covers : public QQmlNetworkAccessManagerFactory {
public:
    QNetworkAccessManager *create(QObject *parent) override;
};

/// Carries what the window does to Swift, and what Swift says to the window.
class Vela : public QObject {
    Q_OBJECT
public:
    explicit Vela(Pictures &pictures) : pictures(pictures) {}
    VelaHost host();

    Q_INVOKABLE void search(const QString &text) { vela_search(text.toUtf8().constData()); }
    Q_INVOKABLE void opened(const QString &kind, const QString &id) { vela_opened(kind.toUtf8().constData(), id.toUtf8().constData()); }
    Q_INVOKABLE void forget(const QString &id) { vela_forget(id.toUtf8().constData()); }
    Q_INVOKABLE void open(const QString &kind, const QString &id) { vela_open(kind.toUtf8().constData(), id.toUtf8().constData()); }
    Q_INVOKABLE void more(const QString &artist, const QString &group) { vela_more(artist.toUtf8().constData(), group.toUtf8().constData()); }
    Q_INVOKABLE void account(const QString &action, const QString &first = {}, const QString &second = {})
    {
        vela_account(action.toUtf8().constData(), first.toUtf8().constData(), second.toUtf8().constData());
    }
    Q_INVOKABLE void change(const QString &action, const QString &id, const QString &first = {}, const QString &second = {}, const QString &third = {})
    {
        vela_change(action.toUtf8().constData(), id.toUtf8().constData(), first.toUtf8().constData(), second.toUtf8().constData(), third.toUtf8().constData());
    }
    /// Not "import": QML then takes the next number in a file for a version.
    Q_INVOKABLE void importing(const QString &action, const QString &first = {}, const QString &second = {})
    {
        vela_import(action.toUtf8().constData(), first.toUtf8().constData(), second.toUtf8().constData());
    }
    Q_INVOKABLE QStringList covers(const QString &address, double points) const
    {
        if (address.isEmpty()) return {};
        char *lines = vela_covers(address.toUtf8().constData(), points);
        const QStringList all = QString::fromUtf8(lines).split(u'\n', Qt::SkipEmptyParts);
        free(lines);
        return all;
    }
    /// The files behind the key that the desktop hands over when files are dropped on an installed Vela, which can't see them itself.
    Q_INVOKABLE QStringList dropped(const QByteArray &key) const;
    Q_INVOKABLE void homeAgain() { vela_home_again(); }
    Q_INVOKABLE void copyLink(const QString &kind, const QString &id) { vela_copy_link(kind.toUtf8().constData(), id.toUtf8().constData()); }
    Q_INVOKABLE void copy(const QString &text) { QGuiApplication::clipboard()->setText(text); }
    Q_INVOKABLE void play(const QString &id) { vela_play(id.toUtf8().constData()); }
    Q_INVOKABLE void playList(const QStringList &ids, int place, int shuffles) { vela_play_list(ids.join('\n').toUtf8().constData(), place, shuffles); }
    Q_INVOKABLE void add(const QStringList &ids) { vela_add(ids.join('\n').toUtf8().constData()); }
    Q_INVOKABLE void addPage(const QString &kind, const QString &id) { vela_add_page(kind.toUtf8().constData(), id.toUtf8().constData()); }
    Q_INVOKABLE void set(const QString &name, const QString &value) { vela_set(name.toUtf8().constData(), value.toUtf8().constData()); }
    Q_INVOKABLE void storage(bool clears) { vela_storage(clears); }
    Q_INVOKABLE void toggle() { vela_toggle(); }
    Q_INVOKABLE void next() { vela_next(); }
    Q_INVOKABLE void previous() { vela_previous(); }
    Q_INVOKABLE void seek(double seconds) { vela_seek(seconds); }
    Q_INVOKABLE void retry() { vela_retry(); }
    Q_INVOKABLE void jump(const QString &entry) { vela_jump(entry.toUtf8().constData()); }
    Q_INVOKABLE void move(const QString &entry, int place) { vela_move(entry.toUtf8().constData(), place); }
    Q_INVOKABLE void remove(const QString &entry) { vela_remove(entry.toUtf8().constData()); }
    Q_INVOKABLE void clear() { vela_clear(); }
    Q_INVOKABLE void shuffle() { vela_shuffle(); }
    Q_INVOKABLE void repeats() { vela_repeat(); }
    Q_INVOKABLE void volume(double level) { vela_volume(level); }
    Q_INVOKABLE void sleep(int minutes) { vela_sleep(minutes); }
    Q_INVOKABLE void mute() { vela_mute(); }
    Q_INVOKABLE void outputs() { vela_outputs(); }
    Q_INVOKABLE void prepare() { vela_prepare(); }
    Q_INVOKABLE void output(const QString &name) { vela_output(name.toUtf8().constData()); }

signals:
    void message(const QVariantMap &message);

private:
    Pictures &pictures;
};
