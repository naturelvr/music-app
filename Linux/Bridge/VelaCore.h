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

/// The queue. `entry`: the name of a song's place in it, from the message "queue".
void vela_jump(const char *entry);
/// `place`: 0 is right after the song that plays.
void vela_move(const char *entry, int32_t place);
void vela_remove(const char *entry);
void vela_clear(void);
void vela_shuffle(void);
/// Off, all, one, off.
void vela_repeat(void);

/// 0...1
void vela_volume(double level);
void vela_mute(void);
/// Asks for the message "outputs".
void vela_outputs(void);
void vela_output(const char *name);

/// From the main thread: when `vela_main_handle` can be read, `vela_main_run` runs what Swift wants done there.
int32_t vela_main_handle(void);
void vela_main_run(void);

#ifdef __cplusplus
}
#endif
