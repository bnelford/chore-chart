#!/bin/sh
# Xcode build phase: copies public/index.html into the app, pointing its CDN
# scripts at the copies in ChoreChart/Libraries so the app works offline.
# Stops the build if a copy doesn't match the version pinned in index.html.
#
# Usage: prepare-web.sh <index.html> <libraries folder> <output file>
set -eu
page=$1 libraries=$2 output=$3

# The app makes PDFs natively, so it leaves these two out.
unused='html2canvas|jspdf'

grep -E '<script src="https://' "$page" | grep -vE "$unused" | while read -r tag; do
  url=$(printf '%s' "$tag" | sed -E 's/.*src="([^"]+)".*/\1/')
  pinned=$(printf '%s' "$tag" | sed -E 's/.*integrity="sha384-([^"]+)".*/\1/')
  file="$libraries/$(basename "$url")"
  actual=$(openssl dgst -sha384 -binary "$file" | openssl base64 -A) || actual=missing
  if [ "$actual" != "$pinned" ]; then
    echo "error: $file doesn't match index.html. Update it with: curl -fL '$url' -o '$file'" >&2
    exit 1
  fi
done

# The web font is dropped too: the page falls back to the system font.
sed -E \
  -e "/<script src=\"https:.*($unused)/d" \
  -e 's#<script src="https://[^"]*/([^"/]+)"[^>]*>#<script src="\1">#' \
  -e '/<link$/,/\/>$/d' \
  "$page" > "$output"

if grep -nE '<script src="https?:|<link' "$output" >&2; then
  echo "error: index.html loads something from the internet that prepare-web.sh doesn't handle" >&2
  exit 1
fi
