// A few things Apple's systems bring along and Swift on Linux doesn't: the keyring, SHA-256, packing and unpacking.
#pragma once
#include <stdint.h>

/// GNOME's keyring (the desktop's Secret Service). 0: done, 1: nothing is kept there, 2: it can't be opened.
int32_t laptop_keyring_read(char **secret);
int32_t laptop_keyring_save(const char *secret);
int32_t laptop_keyring_remove(void);
void laptop_keyring_free(char *secret);

void laptop_sha256(const uint8_t *bytes, int64_t count, uint8_t out[32]);

/// Unpacks what `NSData.compressed(using: .zlib)` packed on the iPhone. Gives the size, or -1; `out` is freed with `free`.
int64_t laptop_unpack(const uint8_t *bytes, int64_t count, uint8_t **out);

/// One file of a zip: `size` bytes into `out`. Gives how many there were, or -1.
int64_t laptop_inflate(const uint8_t *bytes, int64_t count, uint8_t *out, int64_t size);

/// Packed as `laptop_unpack` takes it, for the iPhone to unpack.
int64_t laptop_pack(const uint8_t *bytes, int64_t count, uint8_t **out);
