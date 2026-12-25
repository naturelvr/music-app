#pragma once
#include <QHash>
#include <QImage>
#include <QMutex>
#include <QObject>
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

/// Carries what the window does to Swift, and what Swift says to the window.
class Vela : public QObject {
    Q_OBJECT
public:
    explicit Vela(Pictures &pictures) : pictures(pictures) {}
    VelaHost host();

    Q_INVOKABLE void search(const QString &text) { vela_search(text.toUtf8().constData()); }
    Q_INVOKABLE void play(const QString &id) { vela_play(id.toUtf8().constData()); }
    Q_INVOKABLE void toggle() { vela_toggle(); }
    Q_INVOKABLE void next() { vela_next(); }
    Q_INVOKABLE void previous() { vela_previous(); }
    Q_INVOKABLE void seek(double seconds) { vela_seek(seconds); }
    Q_INVOKABLE void retry() { vela_retry(); }

signals:
    void message(const QVariantMap &message);

private:
    Pictures &pictures;
};
