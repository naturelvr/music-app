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
    /// The middle of a picture file as a square JPEG, at most `side` pixels wide. Gives its size, 0 if it can't be read; `out` is
    /// freed with `free`.
    int64_t (*squarePicture)(const uint8_t *bytes, int64_t count, int32_t side, uint8_t **out);
} VelaHost;

/// Once, before everything else. `folder`: where the visitor ID is kept. `details`: the file with what signing in needs.
/// `scale`: screen pixels per point.
void vela_start(const VelaHost *host, const char *folder, const char *details, double scale);
void vela_stop(void);

void vela_search(const char *text);
/// Something was opened from Search: it goes to the top of what was opened last. `kind`: song, artist, album, playlist.
void vela_opened(const char *kind, const char *id);
/// Out of what was opened last; empty: all of it.
void vela_forget(const char *id);

/// Asks for the message "page", or "pageFailed", with the name "<kind>:<id>". `id` can be "song:" and a song's:
/// its artist or album.
void vela_open(const char *kind, const char *id);
/// The rest of an artist's "albums" or "singles": the message "pageReleases".
void vela_more(const char *artist, const char *group);
/// Signing in and out, one step at a time: "google", "browser" (its page again), "stopGoogle", "signIn" (email, password),
/// "create" (email, password), "forgot" (email), "code" (code), "sendAgain", "newPassword" (password), "loadAgain", "signOut",
/// "leftCode" (back from the code's page)
/// and "look" when the window is used again. The first start: "profile" (name, the address of a photo or ""), "started" when it is
/// over; "artists" opens the page to pick them, "loadArtists" tries again, "findArtists" (words), "pickArtist" (id), "keepArtists":
/// the messages "artists" and "foundArtists". The messages "account" and "form" say what came of it.
void vela_account(const char *action, const char *first, const char *second);
/// Changes the library. "song" (Liked Songs), "artist", "album", "playlist": `id`, "true" or "false". "new": a playlist, with the
/// song `id` in it or "", its name; the message "made" follows. "put": playlist `id`, "true" or "false", song. "order": the songs it
/// was opened with and those that stay, one a line. "details": name, description, the address of a new photo or "". "delete".
void vela_change(const char *action, const char *id, const char *first, const char *second, const char *third);
/// Import music. "look": asks for the message "import", which also comes by itself. "link" (the address), "leaveLink" (its page is
/// left), "files" (their addresses, one a line): "importGo" follows with the page to open, or what went wrong in "import". What is in
/// the file: "list" (a playlist's place, or "all"), "liked", "plays" switch it on or off, "startFile". "job" (id): this import's page
/// is open, the message "importJob" comes; for it "add", "pick" (the song's place, a version or ""), "remove". "removeHistory"
/// (service). "listen" (a version), "listeningOver": the message "listening".
void vela_import(const char *action, const char *first, const char *second);
/// Where a cover of an import can be fetched as wide as `points`, best first, one a line. Freed with `free`.
char *vela_covers(const char *address, double points);
/// "Try again" on Home.
void vela_home_again(void);
/// Asks for the message "copy" with the address.
void vela_copy_link(const char *kind, const char *id);

// Songs are named by their video IDs; the window has shown them all before. Several: one a line.

/// One song; similar ones follow.
void vela_play(const char *videoID);
/// `place`: the song to begin with, -1: any. `shuffles`: 1, 0, or -1 for as it was.
void vela_play_list(const char *videoIDs, int32_t place, int32_t shuffles);
/// Add to Queue.
void vela_add(const char *videoIDs);
void vela_add_page(const char *kind, const char *id);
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
/// The sleep timer: minutes, -1 for the end of the track, 0 for off. The message "sleep" follows.
void vela_sleep(int32_t minutes);
/// Asks for the message "outputs".
void vela_outputs(void);
/// The list of devices opens.
void vela_prepare(void);
void vela_output(const char *name);

/// "autoplay", "evenVolume", "libraryIsGrid" and "libraryByTitle": "true" or "false"; "accent": "#0091ff". The message "settings" follows.
void vela_set(const char *name, const char *value);
/// Asks for the message "storage"; 1 empties it first.
void vela_storage(int32_t clears);

/// From the main thread: when `vela_main_handle` can be read, `vela_main_run` runs what Swift wants done there.
int32_t vela_main_handle(void);
void vela_main_run(void);

#ifdef __cplusplus
}
#endif
