// The whole connection between Vela's Swift and the Qt window: plain C, so both sides understand it.
#pragma once
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/// What the window does for Swift. Called from any thread.
typedef struct {
    void *context;
    /// Something changed; `json` is only valid during the call.
    void (*message)(void *context, const char *json);
    /// Reads a picture file (JPEG, PNG) and keeps it under `name`. 1 if it could be read.
    int32_t (*keepPicture)(void *context, const char *name, const uint8_t *bytes, int64_t count);
    /// Keeps finished pixels (four bytes each, red first) under `name`.
    void (*keepPixels)(void *context, const char *name, const uint8_t *bytes, int32_t width, int32_t height);
    /// A kept picture at another size, four bytes a pixel, blue first. `crop`: fills the size and cuts off
    /// what is too much; otherwise it is squeezed. 1 if there is such a picture.
    int32_t (*sample)(void *context, const char *name, int32_t width, int32_t height, int32_t crop, uint8_t *out);
} VelaHost;

/// Once, before everything else. `folder`: where the visitor ID is kept. `scale`: screen pixels per point.
void vela_start(const VelaHost *host, const char *folder, double scale);
void vela_stop(void);

void vela_search(const char *text);
/// A song from the list.
void vela_play(const char *videoID);
void vela_toggle(void);
void vela_next(void);
void vela_previous(void);
void vela_seek(double seconds);
/// "Try again" in the player.
void vela_retry(void);

#ifdef __cplusplus
}
#endif
