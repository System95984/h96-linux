#!/bin/bash
# Friday Night Funkin' Rewritten na Linuxa ARM64 (H96 Pro+, Raspberry Pi i inne z Debianem).
#   bash fnf.sh          pobierz i zainstaluj
#   bash fnf.sh usun     odinstaluj
# Gra: https://github.com/HTV04/funkin-rewritten (kod GPL-3.0, oryginał: The Funkin' Crew)
set -u
REPO=https://github.com/HTV04/funkin-rewritten
TAG=v1.1.0-beta.2-1
SHA=cf440f537fed0119306559dc0ad96d762e2fc165
DIR="$HOME/.local/share/fnf-rewritten"
ZAP="$HOME/.local/share/love/funkin-rewritten"
BIN="$HOME/.local/bin/fnf"
IKONA="$HOME/.local/share/applications/fnf-rewritten.desktop"
die() { printf '\n❌ %s\n' "$*" >&2; exit 1; }
say() { printf '\n▶ %s\n' "$*"; }
[ "$(id -u)" != 0 ] || die "Uruchom bez sudo."

if [ "${1:-}" = usun ]; then
  rm -f "$BIN" "$IKONA"
  [ -f "$DIR/src/love/main.lua" ] && rm -rf "$HOME/.local/share/fnf-rewritten"
  echo "✅ Usunięto grę. Ustawienia zostały w: $ZAP"; exit 0
fi

say "Instaluję LÖVE (silnik gry)..."
if ! command -v love >/dev/null || ! command -v git >/dev/null; then
  sudo apt-get update && sudo apt-get install -y love git || die "Nie udało się zainstalować LÖVE."
fi

if [ "$(git -C "$DIR" rev-parse HEAD 2>/dev/null)" = "$SHA" ] && [ -f "$DIR/src/love/main.lua" ]; then
  say "Gra jest już pobrana."
else
  [ -e "$DIR" ] && die "Folder $DIR już jest, ale niepełny. Usuń go i uruchom jeszcze raz."
  WOLNE=$(df -Pm "$HOME" | awk 'NR==2{print $4}')
  [ "$WOLNE" -gt 600 ] || die "Za mało miejsca: $WOLNE MB, potrzeba ok. 600 MB."
  say "Pobieram FNF Rewritten (ok. 130 MB)..."
  mkdir -p "$(dirname "$DIR")"; TMP=$(mktemp -d "$(dirname "$DIR")/fnf.XXXXXX") || die "Brak dostępu do folderu."
  git clone --filter=blob:none --no-checkout --depth 1 -b "$TAG" "$REPO" "$TMP/g" || die "Pobieranie się nie udało. Sprawdź internet."
  # bez tekstur DDS: Mali ich nie obsługuje, a zajmują ponad 500 MB
  git -C "$TMP/g" sparse-checkout set --no-cone '/src/love/' '!/src/love/images/dds/' '/LICENSE' '/README.md' \
    && git -C "$TMP/g" checkout -q || die "Nie udało się rozpakować gry."
  [ "$(git -C "$TMP/g" rev-parse HEAD)" = "$SHA" ] || die "Pobrała się inna wersja, niż powinna."
  mv "$TMP/g" "$DIR" && rmdir "$TMP" || die "Nie udało się przenieść gry."
fi

if [ ! -f "$ZAP/settings.ini" ]; then
  mkdir -p "$ZAP"
  cat > "$ZAP/settings.ini" <<'I'
[Video]
width=1280
height=720
fullscreen=false
fullscreenType=desktop
vsync=1
hardwareCompression=false

[Audio]
volume=0.7

[Game]
dfjk=false
downscroll=false
kadeInput=false

[Advanced]
showDebug=false

[Data]
settingsVer=4
I
fi

mkdir -p "$(dirname "$BIN")" "$(dirname "$IKONA")"
cat > "$BIN" <<'L'
#!/bin/bash
# fnf        zwykle (karta graficzna)
# fnf cpu    rysowanie procesorem, mniejsze okno (gdy grafika się psuje)
# fnf fps    pokaż / ukryj licznik klatek
U="$HOME/.local/share/love/funkin-rewritten/settings.ini"
w() { sed -i "s/^width=.*/width=$1/; s/^height=.*/height=$2/" "$U"; }
case "${1:-}" in
  fps) if grep -q '^showDebug=fps' "$U"; then sed -i 's/^showDebug=.*/showDebug=false/' "$U"; else sed -i 's/^showDebug=.*/showDebug=fps/' "$U"; fi; grep '^showDebug' "$U"; exit;;
  cpu) export LIBGL_ALWAYS_SOFTWARE=1; w 640 360;;
  *) w 1280 720;;
esac
exec love "$HOME/.local/share/fnf-rewritten/src/love"
L
chmod +x "$BIN"
cat > "$IKONA" <<D
[Desktop Entry]
Type=Application
Name=Friday Night Funkin' Rewritten
Comment=Gra rytmiczna
Exec=$BIN
Icon=love
Categories=Game;
Actions=cpu;

[Desktop Action cpu]
Name=Uruchom bez karty graficznej
Exec=$BIN cpu
D
printf '\n✅ Gotowe! Gra jest w menu programów, w dziale Gry.\n   Z terminala: ~/.local/bin/fnf\n   Gdy obraz się psuje: ~/.local/bin/fnf cpu\n   Sterowanie: strzałki lub WASD, Enter = wybierz, Esc = wróć\n'
