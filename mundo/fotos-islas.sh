#!/bin/bash
# Las fotos de las islas para las islas vecinas de la web (static/vecinas.js): static/islas/<id>.webp, 360×360.
# Vuelve a sacarlas si cambias una isla (monta-islas.py) o el archipiélago (monta-archi.py). Tarda ~1 min por isla:
# chromium pinta el 3D con swiftshader y espera 9 s (--timeout; con --virtual-time-budget el bucle de animación no acaba).
set -euo pipefail
cd "$(dirname "$0")/../static"
mkdir -p islas
tmp=$(mktemp -d)
for id in pueblo pendientes ruina arbol embalse inversion archipielago; do
  if [ "$id" = archipielago ]; then url="file://$PWD/archipielago.html?modo=escenario"; else url="file://$PWD/isla-$id.html"; fi
  timeout 120 chromium --headless=new --no-sandbox --hide-scrollbars --enable-unsafe-swiftshader --window-size=400,400 \
    --timeout=9000 --screenshot="$tmp/$id.png" "$url" >/dev/null 2>&1 || true
  [ -s "$tmp/$id.png" ] || { echo "sin foto: $id"; continue; }
  python3 -c "from PIL import Image; Image.open('$tmp/$id.png').convert('RGB').resize((360,360)).save('islas/$id.webp', quality=82)"
  echo "islas/$id.webp"
done
rm -rf "$tmp"
