#!/usr/bin/env python3
"""Records responses of the local test server as JSON fixtures for NavidromeKit.

Usage (the server must be running):  DevServer/record-fixtures.py
The fixtures contain only responses, no credentials.
The German playlist name, comment and IDs below are test data the tests compare against.
"""
import hashlib
import json
import pathlib
import secrets
import urllib.parse
import urllib.request

HERE = pathlib.Path(__file__).resolve().parent
OUT = HERE.parent / "Packages/NavidromeKit/Tests/NavidromeKitTests/Fixtures"

env = dict(
    line.split("=", 1)
    for line in (HERE / "dev.env").read_text().splitlines()
    if "=" in line and not line.startswith("#")
)
BASE = env["NAVIDROME_TEST_URL"]
USER = env["NAVIDROME_TEST_USER"]
PASSWORD = env["NAVIDROME_TEST_PASSWORD"]


def call(endpoint, params=(), password=PASSWORD):
    salt = secrets.token_hex(6)
    token = hashlib.md5((password + salt).encode()).hexdigest()
    query = [("u", USER), ("t", token), ("s", salt), ("v", "1.16.1"), ("c", "NaviTunesFixtures"), ("f", "json")]
    query += list(params)
    url = f"{BASE}/rest/{endpoint}.view?{urllib.parse.urlencode(query)}"
    with urllib.request.urlopen(url) as response:
        return json.load(response)


def record(name, endpoint, params=(), **kwargs):
    data = call(endpoint, params, **kwargs)
    (OUT / f"{name}.json").write_text(json.dumps(data, indent=2, ensure_ascii=False) + "\n")
    status = data["subsonic-response"]["status"]
    print(f"{name:28} {status}")
    return data["subsonic-response"]


OUT.mkdir(parents=True, exist_ok=True)

# --- Set up the initial state ---------------------------------------------------
albums = call("getAlbumList2", [("type", "alphabeticalByName"), ("size", 50)])["subsonic-response"]["albumList2"]["album"]
by_name = {a["name"]: a for a in albums}
flac_album = by_name["Erste Schwingung"]
songs = call("getAlbum", [("id", flac_album["id"])])["subsonic-response"]["album"]["song"]

call("star", [("id", songs[0]["id"]), ("albumId", flac_album["id"]), ("artistId", flac_album["artistId"])])
call("setRating", [("id", songs[0]["id"]), ("rating", 4)])
call("scrobble", [("id", songs[1]["id"]), ("submission", "true")])

for playlist in call("getPlaylists")["subsonic-response"].get("playlists", {}).get("playlist", []):
    call("deletePlaylist", [("id", playlist["id"])])
created = call("createPlaylist", [("name", "Fixture-Liste")] + [("songId", s["id"]) for s in songs[:3]])
playlist_id = created["subsonic-response"]["playlist"]["id"]
call("updatePlaylist", [("playlistId", playlist_id), ("comment", "Für die Tests"), ("public", "false")])

call("savePlayQueue", [("id", s["id"]) for s in songs[:3]] + [("current", songs[1]["id"]), ("position", 1234)])

# --- Record ----------------------------------------------------------------------
record("ping", "ping")
record("getOpenSubsonicExtensions", "getOpenSubsonicExtensions")
record("getMusicFolders", "getMusicFolders")
record("getScanStatus", "getScanStatus")
record("getArtists", "getArtists")
record("getArtist", "getArtist", [("id", flac_album["artistId"])])
record("getAlbum", "getAlbum", [("id", flac_album["id"])])
record("getAlbum-multidisc", "getAlbum", [("id", by_name["Größe & Maße +1"]["id"])])
record("getAlbum-compilation", "getAlbum", [("id", by_name["Testbild Hits"]["id"])])
record("getSong", "getSong", [("id", songs[0]["id"])])
record("getAlbumList2", "getAlbumList2", [("type", "alphabeticalByName"), ("size", 50)])
record("getAlbumList2-empty", "getAlbumList2", [("type", "alphabeticalByName"), ("size", 50), ("offset", 500)])
record("getGenres", "getGenres")
record("search3", "search3", [("query", "schwing"), ("artistCount", 5), ("albumCount", 5), ("songCount", 5)])
record("search3-all-songs", "search3", [("query", ""), ("artistCount", 0), ("albumCount", 0), ("songCount", 500)])
record("search3-empty", "search3", [("query", "gibtesnicht")])
record("getStarred2", "getStarred2")
record("getRandomSongs", "getRandomSongs", [("size", 3)])
record("getSimilarSongs2", "getSimilarSongs2", [("id", flac_album["artistId"]), ("count", 5)])
record("getPlaylists", "getPlaylists")
record("getPlaylist", "getPlaylist", [("id", playlist_id)])
record("getPlayQueue", "getPlayQueue")
record("getLyricsBySongId", "getLyricsBySongId", [("id", songs[0]["id"])])
record("getInternetRadioStations", "getInternetRadioStations")
record("error-wrong-password", "ping", password="falsch")
record("error-not-found", "getAlbum", [("id", "gibt-es-nicht")])
