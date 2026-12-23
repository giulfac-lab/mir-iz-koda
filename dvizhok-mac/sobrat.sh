#!/bin/bash
# Собирает движок и остров. Запускать после каждой правки файлов *.swift или terrain.c (шейдер пересобирать не нужно).
set -e; cd "$(dirname "$0")"
if [ ! -s data/height.bin ] || [ engine/terrain.c -nt data/height.bin ]; then
  echo "выращиваю остров…"; clang -O3 -ffast-math -o engine/terrain engine/terrain.c -lm; mkdir -p proby
  ./engine/terrain data/height.bin proby/ostrov.pgm; sips -s format png proby/ostrov.pgm --out proby/ostrov.png >/dev/null 2>&1 || true; rm -f proby/ostrov.pgm; echo "вид острова сверху: proby/ostrov.png"
fi
swiftc -O -swift-version 5 -o engine/mir engine/nastroyki.swift engine/main.swift engine/mesh.swift engine/scene.swift
echo "движок собран"
