#!/bin/bash
# Весь ролик: кадры → звук → gotovo/mir.mp4. Прервался — запусти снова, готовые кадры не пересчитываются.
# Черновик: W=960 H=540 SPP=12 ./chistovik.sh     Чистовик: ./chistovik.sh (1920×1080, 64 луча)
set -e; cd "$(dirname "$0")"; W=${W:-1920}; H=${H:-1080}; SPP=${SPP:-64}; D="kadry-${W}x${H}-${SPP}"; mkdir -p gotovo
# кадры старой версии сцены не годятся: правил код — удали папку kadry-*
if [ -d "$D" ] && [ -n "$(find engine data -newer "$D/.nachato" \( -name '*.swift' -o -name '*.metal' -o -name 'height.bin' \) 2>/dev/null | head -1)" ]; then echo "сцена изменилась после начала рендера: удали папку $D и запусти снова"; exit 1; fi
mkdir -p "$D"; [ -f "$D/.nachato" ] || touch "$D/.nachato"
./engine/mir kadry --w $W --h $H --spp $SPP --out "$D" 2>/dev/null
PY=python3; [ -x .venv/bin/python ] && PY=.venv/bin/python; "$PY" zvuk/zvuk.py
ffmpeg -nostdin -v error -y -framerate 30 -i "$D/%04d.jpg" -i zvuk/zvuk.wav -vf "scale=out_color_matrix=bt709:out_range=tv,format=yuv420p" -c:v libx264 -preset slow -crf 17 -colorspace bt709 -color_primaries bt709 -color_trc bt709 -c:a aac -b:a 256k -shortest -movflags +faststart gotovo/mir.mp4
ffmpeg -nostdin -v error -i gotovo/mir.mp4 -f null - && ffprobe -v error -show_entries stream=codec_name,width,height,nb_frames,duration -of csv=p=0 gotovo/mir.mp4 && echo "готово: gotovo/mir.mp4"
