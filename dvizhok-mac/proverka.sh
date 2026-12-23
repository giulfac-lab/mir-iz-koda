#!/bin/bash
# Что есть на этом компьютере и какой движок брать
cd "$(dirname "$0")"; ok=1; say(){ printf '%-10s %s\n' "$1" "$2"; }
if [ "$(uname)" != Darwin ] || [ "$(uname -m)" != arm64 ]; then echo "Это не Мак с чипом Apple → бери dvizhok-brauzer"; exit 1; fi
say чип "$(sysctl -n machdep.cpu.brand_string)"; v=$(sw_vers -productVersion); say macOS "$v"; [ "${v%%.*}" -ge 15 ] || { ok=0; echo "  нужна macOS 15 или новее → обнови или бери dvizhok-brauzer"; }
xcrun --find swiftc >/dev/null 2>&1 && say swiftc есть || { ok=0; say swiftc "нет → xcode-select --install"; }
command -v ffmpeg >/dev/null && say ffmpeg есть || { ok=0; say ffmpeg "нет → brew install ffmpeg"; }
PY=python3; [ -x .venv/bin/python ] && PY=.venv/bin/python; "$PY" -c 'import numpy, scipy' 2>/dev/null && say звук "numpy и scipy есть" || { say звук "пока нет, понадобится на шаге со звуком → python3 -m venv .venv && .venv/bin/pip install numpy scipy"; }
say диск "свободно $(df -h . | awk 'NR==2{print $4}') (кадры 1080p занимают около 1 ГБ)"
[ $ok = 1 ] && echo "всё готово → ./sobrat.sh" || exit 1
