#include "Laptop.h"
#include <libsecret/secret.h>
#include <stdlib.h>
#include <zlib.h>

/* Another copy of Vela beside the normal one has its own key, as it has its own files (main.cpp). So has the install package. */
static const char *account_name(void)
{
    const char *copy = getenv("VELA_COPY");
    if (copy && *copy) return copy;
    const char *package = getenv("FLATPAK_ID");
    return package && *package ? package : "vela";
}

static const SecretSchema *schema(void)
{
    static const SecretSchema account = {"com.naturelvr.vela.account", SECRET_SCHEMA_NONE, {{"account", SECRET_SCHEMA_ATTRIBUTE_STRING}, {NULL, 0}}};
    return &account;
}

int32_t laptop_keyring_read(char **secret)
{
    GError *error = NULL;
    *secret = secret_password_lookup_sync(schema(), NULL, &error, "account", account_name(), NULL);
    if (error) {
        g_error_free(error);
        return 2;
    }
    return *secret ? 0 : 1;
}

int32_t laptop_keyring_save(const char *secret)
{
    GError *error = NULL;
    secret_password_store_sync(schema(), SECRET_COLLECTION_DEFAULT, "Vela account", secret, NULL, &error, "account", account_name(), NULL);
    if (!error) return 0;
    g_error_free(error);
    return 2;
}

int32_t laptop_keyring_remove(void)
{
    GError *error = NULL;
    const gboolean removed = secret_password_clear_sync(schema(), NULL, &error, "account", account_name(), NULL);
    if (!error) return removed ? 0 : 1;
    g_error_free(error);
    return 2;
}

void laptop_keyring_free(char *secret) { secret_password_free(secret); }

void laptop_sha256(const uint8_t *bytes, int64_t count, uint8_t out[32])
{
    gsize size = 32;
    GChecksum *sum = g_checksum_new(G_CHECKSUM_SHA256);
    g_checksum_update(sum, bytes, count);
    g_checksum_get_digest(sum, out, &size);
    g_checksum_free(sum);
}

int64_t laptop_unpack(const uint8_t *bytes, int64_t count, uint8_t **out)
{
    // The server keeps no account over 40 MB; nothing real unpacks to more than this.
    const size_t most = 400u << 20;
    size_t room = (size_t)count * 6 + 1024, size = 0;
    uint8_t *data = malloc(room);
    // Apple's "zlib" has no header.
    z_stream stream = {.next_in = (Bytef *)bytes, .avail_in = (uInt)count};
    if (!data || inflateInit2(&stream, -MAX_WBITS) != Z_OK) {
        free(data);
        return -1;
    }
    int state = Z_OK;
    while (state == Z_OK) {
        if (size == room) {
            uint8_t *more = room < most ? realloc(data, room * 2) : NULL;
            if (!more) break;
            data = more;
            room *= 2;
        }
        const uInt free_ = (uInt)(room - size);
        stream.next_out = data + size;
        stream.avail_out = free_;
        state = inflate(&stream, Z_NO_FLUSH);
        size += free_ - stream.avail_out;
    }
    inflateEnd(&stream);
    if (state != Z_STREAM_END) {
        free(data);
        return -1;
    }
    *out = data;
    return (int64_t)size;
}

int64_t laptop_pack(const uint8_t *bytes, int64_t count, uint8_t **out)
{
    z_stream stream = {.next_in = (Bytef *)bytes, .avail_in = (uInt)count};
    if (deflateInit2(&stream, Z_DEFAULT_COMPRESSION, Z_DEFLATED, -MAX_WBITS, 8, Z_DEFAULT_STRATEGY) != Z_OK) return -1;
    const uLong room = deflateBound(&stream, (uLong)count);
    uint8_t *data = malloc(room);
    stream.next_out = data;
    stream.avail_out = (uInt)room;
    const int state = data ? deflate(&stream, Z_FINISH) : Z_MEM_ERROR;
    const int64_t size = (int64_t)stream.total_out;
    deflateEnd(&stream);
    if (state != Z_STREAM_END) {
        free(data);
        return -1;
    }
    *out = data;
    return size;
}
