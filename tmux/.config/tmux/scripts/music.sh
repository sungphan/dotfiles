#!/usr/bin/env bash
# Now-playing text for the tmux status bar (catppuccin "music" module).
# Prints "<state> <title> – <artist> [m:ss/m:ss] with a progress fill", or nothing when idle.
# macOS 15.4+ needs media-control (brew install media-control); older macOS
# and Linux can use nowplaying-cli / playerctl.

MAX_LEN=${TMUX_MUSIC_MAX_LEN:-35}
# tmux runs this with a minimal environment; count characters, not bytes,
# so Vietnamese titles are never cut in the middle of a letter.
charmap=$(locale charmap 2>/dev/null)
if [[ $charmap != UTF-8 ]]; then
  for utf8_locale in C.UTF-8 en_US.UTF-8; do
    if [[ $(LC_ALL=$utf8_locale locale charmap 2>/dev/null) == UTF-8 ]]; then
      export LC_ALL=$utf8_locale
      charmap=UTF-8
      break
    fi
  done
fi

fmt_time() {
  local s=$1
  printf '%d:%02d' $((s / 60)) $((s % 60))
}

title="" artist="" elapsed="" duration="" playing=""

if command -v media-control >/dev/null && command -v jq >/dev/null; then
  if metadata=$(
    set -o pipefail
    media-control get --now 2>/dev/null |
      jq -r '[.title // "", .artist // "", (.elapsedTimeNow // 0), (.duration // 0), (.playing // false)] | @tsv | gsub("\t"; "\u001f")' 2>/dev/null
  ); then
    IFS=$'\x1f' read -r title artist elapsed duration playing <<< "$metadata"
  fi
fi
if [[ -z $title ]] && command -v nowplaying-cli >/dev/null &&
  metadata=$(nowplaying-cli get title artist elapsedTime duration playbackRate 2>/dev/null); then
  { read -r title; read -r artist; read -r elapsed; read -r duration; read -r rate; } <<< "$metadata"
  [[ $title == null ]] && title=""
  [[ $artist == null ]] && artist=""
  [[ ${rate%.*} =~ ^[1-9] ]] && playing=true || playing=false
fi
if [[ -z $title ]] && command -v playerctl >/dev/null; then
  IFS=$'\x1f' read -r title artist elapsed duration status < <(
    playerctl metadata --format $'{{title}}\x1f{{artist}}\x1f{{position/1000000}}\x1f{{mpris:length/1000000}}\x1f{{status}}' 2>/dev/null
  )
  [[ $status == Playing ]] && playing=true || playing=false
fi

[[ -z $title ]] && exit 0

text=$title
[[ -n $artist ]] && text="$text – $artist"
if [[ $charmap == UTF-8 ]] && ((${#text} > MAX_LEN)); then
  text="${text:0:MAX_LEN-1}…"
fi

[[ $playing == true ]] && state="󰐊" || state="󰏤"

# Keep track metadata from being interpreted as tmux formats or styles.
text="$state $text"
elapsed=${elapsed%.*}
duration=${duration%.*}
if [[ $duration =~ ^[0-9]+$ ]] && ((10#$duration > 0)); then
  [[ $elapsed =~ ^[0-9]+$ ]] || elapsed=0
  elapsed=$((10#$elapsed))
  duration=$((10#$duration))
  ((elapsed > duration)) && elapsed=$duration
  text="$text [$(fmt_time "$elapsed") / $(fmt_time "$duration")]"
  filled=$((${#text} * elapsed / duration))
  if [[ $charmap == UTF-8 ]] && ((filled > 0)); then
    played=${text:0:filled}
    remaining=${text:filled}
    printf '#[fg=#11111b,bg=#f5c2e7]%s#[fg=#cdd6f4,bg=#313244]%s' "${played//#/##}" "${remaining//#/##}"
    exit 0
  fi
fi

printf '%s' "${text//#/##}"
