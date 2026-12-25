"""A made-up backup of Vela: a playlist, liked songs, an artist, an album, and a name with a photo. backup.py <photo.jpg> <out.json>"""
import base64, json, sys
NOW = 820000000  # seconds since 2001, as Swift writes dates
S = [("4NRXx6U8ABQ", "Blinding Lights", "The Weeknd", "After Hours", "3:20"), ("6Ejga4kJUts", "Zombie", "The Cranberries", "No Need To Argue", "5:06"),
     ("XFkzRNyygfk", "Creep", "Radiohead", "Pablo Honey", "3:56"), ("TR3Vdo5etCQ", "Don't Speak", "No Doubt", "Tragic Kingdom", "4:23")]
cover = lambda s: "https://i.ytimg.com/vi/%s/hqdefault.jpg" % s[0]
song = lambda s: {"videoID": s[0], "title": s[1], "artist": s[2], "album": s[3], "duration": s[4], "artworkURL": cover(s), "isExplicit": False, "isVideo": False}
json.dump({
    "format": "music-app-backup", "version": 1, "createdAt": NOW, "covers": {}, "savedPlaylists": [], "history": [], "playLog": "",
    "playlists": [{"id": "0B9C5B1E-3A53-4B0E-9A55-3F6D2C1E7A01", "name": "Road trip", "createdAt": NOW - 5000, "songs": [{"song": song(s), "addedAt": NOW - 4000 + i} for i, s in enumerate(S)]}],
    "liked": [{"videoID": s[0], "title": s[1], "artist": s[2], "album": s[3], "duration": s[4], "artworkURL": cover(s), "isExplicit": False, "likedAt": NOW - i} for i, s in enumerate(S[:3])],
    "artists": [{"id": "UCrPe3hLA51968GwxHSZ1llw", "name": "Radiohead", "savedAt": NOW}],
    "albums": [{"id": "MPREb_madeupmadeup", "title": "Pablo Honey", "artist": "Radiohead", "kind": "album", "year": 1993, "artworkURL": cover(S[2]), "savedAt": NOW}],
    "profile": {"name": "Mara Lind", "photo": base64.b64encode(open(sys.argv[1], "rb").read()).decode()},
    "settings": {"values": {}}}, open(sys.argv[2], "w"))
