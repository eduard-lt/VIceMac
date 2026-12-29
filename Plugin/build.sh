#!/bin/bash
# Rebuilds the plugin inside Sources/PadPlugin.swift from pad.c. Only needed after changing pad.c: brew install mingw-w64
set -euo pipefail
cd "$(dirname "$0")"
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
x86_64-w64-mingw32-gcc -Os -Wall -Wextra -Werror -shared -nostdlib -s -Wl,-e,DllMain,--no-insert-timestamp -o "$work/pad.asi" pad.c -lkernel32
{ echo "// Built from Plugin/pad.c by Plugin/build.sh. Don't edit."
  echo "enum PadPlugin {"
  echo "    static let source = \"$(shasum -a 256 pad.c | cut -c1-64)\""
  echo "    static let base64 = \"$(base64 -i "$work/pad.asi")\""
  echo "}"; } > ../Sources/PadPlugin.swift
[ -z "${1:-}" ] || cp "$work/pad.asi" "$1"
ls -l "$work/pad.asi" | awk '{print $5 " bytes"}'
