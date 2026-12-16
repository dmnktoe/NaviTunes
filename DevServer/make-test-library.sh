#!/bin/bash
# Generates a small test library of sine tones in DevServer/music.
# Covers: FLAC, MP3, AAC, Opus, a compilation, multiple discs, special characters,
# ReplayGain tags and a gaplessly cut album.
# The artist, album and song names are deliberately German with umlauts: the fixtures
# and tests depend on them, so they are test data, not text to translate.
set -euo pipefail

cd "$(dirname "$0")"
MUSIC="music"

if [ -d "$MUSIC" ] && [ "${1:-}" != "--force" ]; then
  echo "DevServer/music already exists (use --force to regenerate it)."
  exit 0
fi
rm -rf "$MUSIC"
mkdir -p "$MUSIC"

FF="ffmpeg -hide_banner -loglevel error -y"

# cover <folder> <color1> <color2>
cover() {
  $FF -f lavfi -i "gradients=s=600x600:c0=$2:c1=$3:x0=0:y0=0:x1=600:y1=600" \
    -frames:v 1 -update 1 "$1/cover.jpg"
}

# track <folder> <extension> <number> <of> <title> <artist> <album> <album artist> \
#       <year> <genre> <frequency> <duration> [disc] [discs] [compilation] [replaygain]
track() {
  local dir="$1" ext="$2" nr="$3" total="$4" title="$5" artist="$6" album="$7"
  local albumartist="$8" year="$9" genre="${10}" freq="${11}" dur="${12}"
  local disc="${13:-1}" discs="${14:-1}" compilation="${15:-0}" gain="${16:-}"
  local codec=()
  case "$ext" in
    flac) codec=(-c:a flac -ar 44100) ;;
    mp3)  codec=(-c:a libmp3lame -b:a 192k -ar 44100 -id3v2_version 3) ;;
    m4a)  codec=(-c:a aac -b:a 192k -ar 44100) ;;
    opus) codec=(-c:a libopus -b:a 128k) ;;
  esac
  local meta=(
    -metadata "title=$title" -metadata "artist=$artist" -metadata "album=$album"
    -metadata "album_artist=$albumartist" -metadata "date=$year" -metadata "genre=$genre"
    -metadata "track=$nr/$total" -metadata "disc=$disc/$discs"
  )
  if [ "$compilation" = "1" ]; then meta+=(-metadata "compilation=1"); fi
  if [ -n "$gain" ]; then
    meta+=(-metadata "REPLAYGAIN_TRACK_GAIN=$gain dB" -metadata "REPLAYGAIN_TRACK_PEAK=0.988"
           -metadata "REPLAYGAIN_ALBUM_GAIN=-5.00 dB" -metadata "REPLAYGAIN_ALBUM_PEAK=0.990")
  fi
  mkdir -p "$dir"
  local file
  file=$(printf "%s/%d-%02d %s.%s" "$dir" "$disc" "$nr" "$title" "$ext")
  $FF -f lavfi -i "sine=frequency=$freq:duration=$dur:sample_rate=44100" \
    -af "volume=0.5,afade=t=in:d=0.05,afade=t=out:st=$(echo "$dur - 0.05" | bc):d=0.05" \
    -ac 2 "${codec[@]}" "${meta[@]}" "$file"
}

echo "Generating test music ..."

# 1) FLAC album with ReplayGain
A="$MUSIC/Die Sinuswellen/Erste Schwingung"
track "$A" flac 1 5 "Kammerton"        "Die Sinuswellen" "Erste Schwingung" "Die Sinuswellen" 2009 "Electronic" 440 8 1 1 0 "-6.50"
track "$A" flac 2 5 "Oktave"           "Die Sinuswellen" "Erste Schwingung" "Die Sinuswellen" 2009 "Electronic" 880 7 1 1 0 "-7.10"
track "$A" flac 3 5 "Quinte"           "Die Sinuswellen" "Erste Schwingung" "Die Sinuswellen" 2009 "Electronic" 660 9 1 1 0 "-5.80"
track "$A" flac 4 5 "Terz"             "Die Sinuswellen" "Erste Schwingung" "Die Sinuswellen" 2009 "Electronic" 550 6 1 1 0 "-6.00"
track "$A" flac 5 5 "Grundton"         "Die Sinuswellen" "Erste Schwingung" "Die Sinuswellen" 2009 "Electronic" 220 10 1 1 0 "-4.20"
cover "$A" "0x1d3557" "0x457b9d"

# 2) MP3 album by the same artist
A="$MUSIC/Die Sinuswellen/Zweite Schwingung"
track "$A" mp3 1 4 "Sägezahn"          "Die Sinuswellen" "Zweite Schwingung" "Die Sinuswellen" 2011 "Electronic" 330 8
track "$A" mp3 2 4 "Rechteck"          "Die Sinuswellen" "Zweite Schwingung" "Die Sinuswellen" 2011 "Electronic" 392 7
track "$A" mp3 3 4 "Dreieck"           "Die Sinuswellen" "Zweite Schwingung" "Die Sinuswellen" 2011 "Electronic" 494 9
track "$A" mp3 4 4 "Rauschen (Outro)"  "Die Sinuswellen" "Zweite Schwingung" "Die Sinuswellen" 2011 "Electronic" 262 6
cover "$A" "0xe63946" "0xf1faee"

# 3) AAC album
A="$MUSIC/Anna Log/Bandsalat"
track "$A" m4a 1 5 "Vorspulen"         "Anna Log" "Bandsalat" "Anna Log" 1998 "Rock" 294 8
track "$A" m4a 2 5 "Zurückspulen"      "Anna Log" "Bandsalat" "Anna Log" 1998 "Rock" 349 7
track "$A" m4a 3 5 "Seite B"           "Anna Log" "Bandsalat" "Anna Log" 1998 "Rock" 415 9
track "$A" m4a 4 5 "Chromdioxid"       "Anna Log" "Bandsalat" "Anna Log" 1998 "Rock" 466 6
track "$A" m4a 5 5 "Bandende"          "Anna Log" "Bandsalat" "Anna Log" 1998 "Rock" 523 8
cover "$A" "0x2a9d8f" "0xe9c46a"

# 4) Opus album (not directly playable by Apple's decoders)
A="$MUSIC/Kollektiv Rauschen/Weisses Album"
track "$A" opus 1 4 "Stille I"         "Kollektiv Rauschen" "Weißes Album" "Kollektiv Rauschen" 2020 "Ambient" 110 9
track "$A" opus 2 4 "Stille II"        "Kollektiv Rauschen" "Weißes Album" "Kollektiv Rauschen" 2020 "Ambient" 165 8
track "$A" opus 3 4 "Stille III"       "Kollektiv Rauschen" "Weißes Album" "Kollektiv Rauschen" 2020 "Ambient" 196 7
track "$A" opus 4 4 "Stille IV"        "Kollektiv Rauschen" "Weißes Album" "Kollektiv Rauschen" 2020 "Ambient" 147 10
cover "$A" "0xf8f9fa" "0xadb5bd"

# 5) Compilation with various artists
A="$MUSIC/Sampler/Testbild Hits"
track "$A" mp3 1 4 "Farbbalken"        "Die Sinuswellen"    "Testbild Hits" "Various Artists" 2015 "Pop" 587 7 1 1 1
track "$A" mp3 2 4 "Sendeschluss"      "Anna Log"           "Testbild Hits" "Various Artists" 2015 "Pop" 698 8 1 1 1
track "$A" mp3 3 4 "Pausenzeichen"     "Kollektiv Rauschen" "Testbild Hits" "Various Artists" 2015 "Pop" 784 6 1 1 1
track "$A" mp3 4 4 "Störung"           "Frau Frequenz"      "Testbild Hits" "Various Artists" 2015 "Pop" 932 9 1 1 1
cover "$A" "0xffbe0b" "0xfb5607"

# 6) Special characters and two discs
A="$MUSIC/Uenicoede Aerger/Groesse und Masse"
track "$A" flac 1 2 "Straße & Weg"     "Ünïcödé Ärger" "Größe & Maße +1" "Ünïcödé Ärger" 2003 "Hip-Hop/Rap" 311 7 1 2
track "$A" flac 2 2 "100% Öl?"         "Ünïcödé Ärger" "Größe & Maße +1" "Ünïcödé Ärger" 2003 "Hip-Hop/Rap" 370 8 1 2
track "$A" flac 1 2 "C++ (Remix)"      "Ünïcödé Ärger" "Größe & Maße +1" "Ünïcödé Ärger" 2003 "Hip-Hop/Rap" 277 6 2 2
track "$A" flac 2 2 "Ende; Aus"        "Ünïcödé Ärger" "Größe & Maße +1" "Ünïcödé Ärger" 2003 "Hip-Hop/Rap" 233 9 2 2
cover "$A" "0x8338ec" "0x3a86ff"

# 7) Gapless album: one continuous tone sweep, cut sample-accurately into four songs
A="$MUSIC/Die Sinuswellen/Ohne Pause"
mkdir -p "$A"
SWEEP="$A/_sweep.wav"
$FF -f lavfi -i "aevalsrc=0.4*sin(2*PI*(200+10*t)*t):s=44100:d=40" -ac 2 -c:a pcm_s16le "$SWEEP"
for i in 1 2 3 4; do
  start=$(( (i - 1) * 10 ))
  $FF -ss "$start" -t 10 -i "$SWEEP" -c:a flac \
    -metadata "title=Teil $i" -metadata "artist=Die Sinuswellen" -metadata "album=Ohne Pause" \
    -metadata "album_artist=Die Sinuswellen" -metadata "date=2013" -metadata "genre=Electronic" \
    -metadata "track=$i/4" -metadata "disc=1/1" \
    "$A/1-0$i Teil $i.flac"
done
rm "$SWEEP"
cover "$A" "0x06d6a0" "0x118ab2"

count=$(find "$MUSIC" -type f \( -name '*.flac' -o -name '*.mp3' -o -name '*.m4a' -o -name '*.opus' \) | wc -l | tr -d ' ')
echo "Done: $count songs in DevServer/$MUSIC"
