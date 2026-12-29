#!/bin/sh
# SPDX-License-Identifier: EUPL-1.2
# Montre la carte dans une fenêtre, image et son, par un boîtier de capture HDMI (MS2109 : « USB Video »). q pour quitter.
# Il faut ffmpeg et ffplay. Image et son ont un léger retard.
for d in /sys/class/video4linux/video*; do
    case "$(cat "$d/name" 2>/dev/null)" in "USB Video"*) [ "$(cat "$d/index")" = 0 ] && video=/dev/$(basename "$d") ;; esac
done
[ -n "$video" ] || { echo "Aucun boîtier de capture « USB Video »." >&2; exit 1; }
son=$(sed -n 's/^ *[0-9]* \[\(MS2109\) *\].*/\1/p' /proc/asound/cards | head -1)
set -- -f v4l2 -thread_queue_size 64 -input_format mjpeg -video_size 1280x720 -framerate 60 -i "$video"
[ -n "$son" ] && set -- "$@" -f alsa -thread_queue_size 1024 -sample_rate 48000 -channels 2 -i "hw:$son,0"
ffmpeg -hide_banner -loglevel error -fflags nobuffer "$@" -c copy -f nut - |
    ffplay -hide_banner -loglevel error -fflags nobuffer -flags low_delay -framedrop -window_title "Squale sur Tang Nano 20K" -i -
