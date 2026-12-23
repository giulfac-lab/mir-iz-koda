#!/bin/bash
# Лист проб: один кадр на каждую секунду из списка. Пример: ./proby.sh 1.4,3.9,6.4,7.9,9.4,11.0,12.9,15.0,19.0
# Листы нумеруются (list-1, list-2 …), чтобы сравнивать «до» и «после». Быстро и дёшево: 960×540, 16 лучей на точку. Крупная проба: W=1920 H=1080 SPP=48 ./proby.sh 9.4
set -e; cd "$(dirname "$0")"; T="${1:-1.4,3.9,5.6,7.0,8.6,9.8,11.0,12.4,13.4,15.2,18.6,21.2}"
rm -f proby/s_*.jpg; ./engine/mir shot --t "$T" --w "${W:-960}" --h "${H:-540}" --spp "${SPP:-16}" --out proby --name s 2>/dev/null
n=0; args=(); for t in ${T//,/ }; do args+=(-i "proby/s_$t.jpg"); n=$((n+1)); done
k=1; while [ -f "proby/list-$k.jpg" ]; do k=$((k+1)); done
[ $n -gt 1 ] || { echo "проба: proby/s_$T.jpg"; exit 0; }
c=3; [ $n -le 4 ] && c=2; f=""; l=""; for ((i=0;i<n;i++)); do f+="[$i]scale=640:360[v$i];"; x=$((i%c*640)); y=$((i/c*360)); l+="${l:+|}${x}_${y}"; done
s=""; for ((i=0;i<n;i++)); do s+="[v$i]"; done
ffmpeg -nostdin -v error -y "${args[@]}" -filter_complex "$f${s}xstack=inputs=$n:layout=$l:fill=black" -frames:v 1 -q:v 3 "proby/list-$k.jpg" && echo "лист проб: proby/list-$k.jpg"
