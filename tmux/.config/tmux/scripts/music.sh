#!/usr/bin/env bash
# Now-playing text for the tmux status bar (catppuccin "music" module).
# Prints "<state> <title> – <artist> m:ss/m:ss", or nothing when idle.
# macOS 15.4+ needs media-control (brew install media-control); older macOS
# and Linux can use nowplaying-cli / playerctl.

MAX_LEN=${TMUX_MUSIC_MAX_LEN:-35}
# tmux runs this with a minimal environment; count characters, not bytes,
# so Vietnamese titles are never cut in the middle of a letter.
export LC_ALL=${LC_ALL:-en_US.UTF-8}

fmt_time() {
  local s=${1%.*}
  [[ $s =~ ^[0-9]+$ ]] || return
  printf '%d:%02d' $((s / 60)) $((s % 60))
}

title="" artist="" elapsed="" duration="" playing=""

if command -v media-control >/dev/null && command -v jq >/dev/null; then
  IFS=$'\x1f' read -r title artist elapsed duration playing < <(
    media-control get --now 2>/dev/null |
      jq -r '[.title // "", .artist // "", (.elapsedTimeNow // 0), (.duration // 0), (.playing // false)] | @tsv | gsub("\t"; "\u001f")' 2>/dev/null
  )
elif command -v nowplaying-cli >/dev/null; then
  { read -r title; read -r artist; read -r elapsed; read -r duration; read -r rate; } < <(
    nowplaying-cli get title artist elapsedTime duration playbackRate 2>/dev/null
  )
  [[ $title == null ]] && title=""
  [[ $artist == null ]] && artist=""
  [[ ${rate%.*} =~ ^[1-9] ]] && playing=true || playing=false
elif command -v playerctl >/dev/null; then
  IFS=$'\x1f' read -r title artist elapsed duration status < <(
    playerctl metadata --format $'{{title}}\x1f{{artist}}\x1f{{position/1000000}}\x1f{{mpris:length/1000000}}\x1f{{status}}' 2>/dev/null
  )
  [[ $status == Playing ]] && playing=true || playing=false
fi

[[ -z $title ]] && exit 0

text=$title
[[ -n $artist ]] && text="$text – $artist"
if ((${#text} > MAX_LEN)); then
  text="${text:0:MAX_LEN-1}…"
fi

[[ $playing == true ]] && state="󰐊" || state="󰏤"

time=""
e=$(fmt_time "$elapsed")
d=$(fmt_time "$duration")
[[ -n $d && $d != 0:00 ]] && time=" ${e:-0:00}/$d"

printf '%s %s%s' "$state" "$text" "$time"
