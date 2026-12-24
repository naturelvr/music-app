"""A made-up Spotify export with well-known songs, zipped as Spotify does (deflated)."""
import json, random, sys, zipfile
S = [("Blinding Lights", "The Weeknd", "After Hours", "0VjIjW4GlUZAMYd2vXMi3b"), ("Shape of You", "Ed Sheeran", "\u00f7 (Deluxe)", "7qiZfU4dY1lWllzX7mPBI3"),
     ("Someone Like You", "Adele", "21", "1zwMYTA5nlNjZxYrvBB2pV"), ("Creep", "Radiohead", "Pablo Honey", "70LcF31zb1H0PyJoS1Sx1r"),
     ("Mr. Brightside", "The Killers", "Hot Fuss", "003vvx7Niy0yvhvHt4a68B"), ("Zombie", "The Cranberries", "No Need To Argue", None),
     ("Video Games", "Lana Del Rey", "Born To Die", None), ("Do I Wanna Know?", "Arctic Monkeys", "AM", None),
     ("Bohemian Rhapsody", "Queen", "A Night At The Opera", None), ("Don't Speak", "No Doubt", "Tragic Kingdom", None),
     ("Too Sweet", "Hozier", "Unheard", None), ("Lose Yourself", "Eminem", "8 Mile", None), ("Smells Like Teen Spirit", "Nirvana", "Nevermind", None),
     ("Wonderwall", "Oasis", "(What's The Story) Morning Glory?", None), ("Billie Jean", "Michael Jackson", "Thriller", None),
     ("Halfway Home Nobody Made", "Mara Lind Of Nowhere", "None", None), ("Hallelujah (Live)", "Jeff Buckley", "Live at Sin-e", None), ("Linger", "The Cranberries", "Everybody Else Is Doing It", None)]
uri = lambda s: "spotify:track:" + s[3] if s[3] else ""
def playlist(name, songs):
    return {"name": name, "lastModifiedDate": "2024-05-01", "collaborators": [], "numberOfFollowers": 0, "items": [
        {"track": {"trackName": s[0], "artistName": s[1], "albumName": s[2], "trackUri": uri(s)}, "episode": None, "audiobook": None, "localTrack": None,
         "addedDate": "2023-0%d-11" % (i % 9 + 1)} for i, s in enumerate(songs)]}
random.seed(4)
lists = [playlist("Road trip", S[:12]), playlist("Evening", S[5:18]), playlist("Party", S[11:16]), playlist("Rainy days", S[2:9]), playlist("Focus", S[12:18])]
library = {"tracks": [{"artist": s[1], "album": s[2], "track": s[0], "uri": uri(s)} for s in S[::2]], "albums": [], "shows": [], "episodes": [], "bannedTracks": [], "artists": [], "bannedArtists": [], "other": []}
plays = [{"endTime": "%d-%02d-%02d %02d:%02d" % (random.randint(2019, 2026), random.randint(1, 11), random.randint(1, 28), random.randint(0, 23), random.randint(0, 59)),
          "artistName": s[1], "trackName": s[0], "msPlayed": random.choice([4000, 95000, 201000, 188500])} for s in random.choices(S, k=6000)]
plays[17] = {"endTime": "not a date", "artistName": "A", "trackName": "B", "msPlayed": 1}
with zipfile.ZipFile(sys.argv[1], "w", zipfile.ZIP_DEFLATED) as z:
    z.writestr("Spotify Account Data/ReadMeFirst.pdf", b"%PDF-1.4")
    z.writestr("Spotify Account Data/Playlist1.json", json.dumps({"playlists": lists}, indent=2))
    z.writestr("Spotify Account Data/YourLibrary.json", json.dumps(library, indent=2))
    z.writestr("Spotify Account Data/StreamingHistory_music_0.json", json.dumps(plays, indent=2))
