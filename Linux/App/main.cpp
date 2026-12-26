#include "Desktop.h"
#include "Window.h"

#include <QBuffer>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QFile>
#include <QFontDatabase>
#include <QGuiApplication>
#include <QImageReader>
#include <QJsonDocument>
#include <QJsonObject>
#include <QNetworkDiskCache>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QRegularExpression>
#include <QScreen>
#include <QSocketNotifier>
#include <QStandardPaths>
#include <QUrl>
#include <cstdlib>
#include <cstring>

// Four songs: the one that plays, the one before, the next one, and one to spare; each with its blurred copy.
// And the cover of the last page, for its colour.
static constexpr int keptPictures = 9;
static constexpr qint64 keptCovers = 200'000'000;

QNetworkAccessManager *Covers::create(QObject *parent)
{
    auto *manager = new QNetworkAccessManager(parent);
    auto *cache = new QNetworkDiskCache(manager);
    cache->setCacheDirectory(QStandardPaths::writableLocation(QStandardPaths::GenericCacheLocation) + "/" + QGuiApplication::applicationName() + "/covers");
    cache->setMaximumCacheSize(keptCovers);
    manager->setCache(cache);
    return manager;
}

void Pictures::keep(const QString &name, QImage image)
{
    QMutexLocker locker(&lock);
    order.removeAll(name);
    order.append(name);
    images.insert(name, std::move(image));
    while (order.size() > keptPictures) images.remove(order.takeFirst());
}

QImage Pictures::named(const QString &name) const
{
    QMutexLocker locker(&lock);
    return images.value(name);
}

QImage PictureProvider::requestImage(const QString &id, QSize *size, const QSize &)
{
    const QImage image = pictures.named(id);
    if (size) *size = image.size();
    return image;
}

VelaHost Vela::host()
{
    VelaHost host{};
    host.context = this;
    host.message = [](void *context, const char *json) {
        const auto vela = static_cast<Vela *>(context);
        const QVariantMap message = QJsonDocument::fromJson(json).object().toVariantMap();
        // From Swift's threads to the window's.
        QMetaObject::invokeMethod(vela, [vela, message] { emit vela->message(message); }, Qt::QueuedConnection);
    };
    host.keepPicture = [](void *context, const char *name, const uint8_t *bytes, int64_t count) -> int32_t {
        QImage image = QImage::fromData(bytes, int(count));
        if (image.isNull()) return 0;
        static_cast<Vela *>(context)->pictures.keep(QString::fromUtf8(name), image.convertToFormat(QImage::Format_RGB32));
        return 1;
    };
    host.keepPixels = [](void *context, const char *name, const uint8_t *bytes, int32_t width, int32_t height) {
        const QImage image(bytes, width, height, width * 4, QImage::Format_RGBX8888);
        static_cast<Vela *>(context)->pictures.keep(QString::fromUtf8(name), image.convertToFormat(QImage::Format_RGB32));
    };
    host.sample = [](void *context, const char *name, int32_t width, int32_t height, int32_t crop, uint8_t *out) -> int32_t {
        QImage image = static_cast<Vela *>(context)->pictures.named(QString::fromUtf8(name));
        if (image.isNull()) return 0;
        const QSize size(width, height);
        image = image.scaled(size, crop ? Qt::KeepAspectRatioByExpanding : Qt::IgnoreAspectRatio, Qt::SmoothTransformation);
        if (crop) image = image.copy((image.width() - width) / 2, (image.height() - height) / 2, width, height);
        image = image.convertToFormat(QImage::Format_RGB32);
        for (int row = 0; row < height; ++row) std::memcpy(out + row * width * 4, image.constScanLine(row), width * 4);
        return 1;
    };
    host.squarePicture = [](const uint8_t *bytes, int64_t count, int32_t side, uint8_t **out) -> int64_t {
        QByteArray file = QByteArray::fromRawData(reinterpret_cast<const char *>(bytes), count);
        QBuffer source(&file);
        QImageReader reader(&source);
        // A phone's photo lies on its side and says so.
        reader.setAutoTransform(true);
        QImage image = reader.read();
        if (image.isNull()) return 0;
        const int most = qMin(image.width(), image.height());
        image = image.copy((image.width() - most) / 2, (image.height() - most) / 2, most, most);
        if (most > side) image = image.scaled(side, side, Qt::IgnoreAspectRatio, Qt::SmoothTransformation);
        QByteArray jpeg;
        QBuffer target(&jpeg);
        if (!image.convertToFormat(QImage::Format_RGB32).save(&target, "JPEG", 85)) return 0;
        *out = static_cast<uint8_t *>(std::malloc(jpeg.size()));
        std::memcpy(*out, jpeg.constData(), jpeg.size());
        return jpeg.size();
    };
    return host;
}

QStringList Vela::dropped(const QByteArray &key) const
{
    QByteArray name = key;
    // Some programs send the letter that ends a text along.
    while (name.endsWith('\0')) name.chop(1);
    QDBusMessage call = QDBusMessage::createMethodCall("org.freedesktop.portal.Documents", "/org/freedesktop/portal/documents", "org.freedesktop.portal.FileTransfer", "RetrieveFiles");
    call << QString::fromUtf8(name) << QVariantMap();
    const QDBusMessage answer = QDBusConnection::sessionBus().call(call, QDBus::Block, 3000);
    if (answer.type() == QDBusMessage::ErrorMessage) qWarning("dropped files: %s", qPrintable(answer.errorMessage()));
    QStringList files;
    for (const QString &path : answer.type() == QDBusMessage::ReplyMessage ? answer.arguments().value(0).toStringList() : QStringList()) files << QUrl::fromLocalFile(path).toString(QUrl::FullyEncoded);
    return files;
}

/// Apple's font from the folder on this laptop, else Inter, else the desktop's own.
static QString font(const QString &folder, const QString &file)
{
    const int id = QFontDatabase::addApplicationFont(folder + '/' + file);
    if (id >= 0) return QFontDatabase::applicationFontFamilies(id).value(0);
    return QFontDatabase::hasFamily("Inter") ? QStringLiteral("Inter") : QGuiApplication::font().family();
}

int main(int argc, char **argv)
{
    // Grey letter edges, as the desktop is set and as drawn; Qt would colour them.
    qputenv("QSG_DISTANCEFIELD_ANTIALIASING", "gray");
    // Picking a photo opens the desktop's own window for it, outside Vela, and not an old one inside it.
    if (!qEnvironmentVariableIsSet("QT_QPA_PLATFORMTHEME")) qputenv("QT_QPA_PLATFORMTHEME", "xdgdesktopportal");
    QGuiApplication app(argc, argv);
    // Another copy beside the normal Vela, to try things with: its own files, key and name. `VELA_COPY=vela-test-1`
    QString copy = qEnvironmentVariable("VELA_COPY");
    if (copy.isEmpty()) copy = "vela";
    if (!QRegularExpression("^vela[a-z0-9-]*$").match(copy).hasMatch()) qFatal("VELA_COPY: only vela, a-z, 0-9 and -");
    QString shown = "Vela";
    for (const QString &word : copy.split('-').mid(1)) shown += " " + word.left(1).toUpper() + word.mid(1);
    QGuiApplication::setApplicationName(copy);
    QGuiApplication::setApplicationDisplayName(shown);
    // In the install package the desktop knows Vela by the package's name.
    QGuiApplication::setDesktopFileName(qEnvironmentVariable("FLATPAK_ID", copy));

    const QString apple = qEnvironmentVariable("VELA_APPLE", VELA_APPLE);
    const QString text = font(apple, "SF-Pro-Text-Regular.otf");
    const QString title = font(apple, "SF-Pro-Display-Semibold.otf");
    for (const char *heavier : {"SF-Pro-Text-Semibold.otf", "SF-Pro-Display-Bold.otf"}) font(apple, heavier);
    // The pages use the font whose weight and shape can be set freely.
    const QString page = font(apple, "SF-Pro.ttf");
    const bool hasIcons = QFile::exists(apple + "/icons/play.svg");

    Pictures pictures;
    // Never deleted: Swift's threads may still speak to it while the app closes.
    auto *vela = new Vela(pictures);

    // Outlives the engine that uses it.
    Covers covers;
    QQmlApplicationEngine engine;
    engine.setNetworkAccessManagerFactory(&covers);
    engine.addImageProvider("vela", new PictureProvider(pictures));
    engine.rootContext()->setContextProperty("vela", vela);
    engine.rootContext()->setContextProperty("look", QVariantMap{
        {"text", text}, {"title", title}, {"page", page}, {"varies", page == "SF Pro"}, {"version", VELA_VERSION}, {"name", shown},
        {"icons", hasIcons ? "file://" + apple + "/icons/" : QStringLiteral("qrc:/qt/qml/VelaWindow/App/icons/")}});

    Desktop desktop(vela, pictures, QGuiApplication::desktopFileName());
    const VelaHost host = vela->host();
    const QString state = QStandardPaths::writableLocation(QStandardPaths::GenericStateLocation) + "/" + copy;
    vela_start(&host, state.toUtf8().constData(), qEnvironmentVariable("VELA_SERVER", VELA_SERVER).toUtf8().constData(), app.primaryScreen() ? app.primaryScreen()->devicePixelRatio() : 1);

    // What Swift wants done on the main thread.
    QSocketNotifier main(vela_main_handle(), QSocketNotifier::Read);
    QObject::connect(&main, &QSocketNotifier::activated, [] { vela_main_run(); });

    engine.loadFromModule("VelaWindow", "Main");
    const int answer = engine.rootObjects().isEmpty() ? 1 : app.exec();
    vela_stop();
    // Leaves at once: requests that are still under way have nothing to come back to.
    std::_Exit(answer);
}
