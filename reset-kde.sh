#!/bin/bash
# Przywraca czyste KDE Plasma. Zostają: konto, hasło, profilowe, pliki, Chromium, FNF, WiFi i Bluetooth.
# Reszta ustawień, motywy i tapety trafiają do folderu ~/stare-kde (nic nie jest kasowane).
#   sudo bash reset-kde.sh          reset
#   sudo bash reset-kde.sh cofnij   przywróć poprzedni wygląd
set -u
die() { printf '\n❌ %s\n' "$*" >&2; exit 1; }
[ "$(id -u)" = 0 ] || die "Uruchom przez sudo."
U="${2:-${SUDO_USER:-}}"
[ -n "$U" ] && [ "$U" != root ] || die "Uruchom przez sudo ze swojego konta."
H=$(getent passwd "$U" | cut -d: -f6)
[ -n "$H" ] && [ -d "$H/.config" ] || die "Nie znalazłem folderu użytkownika $U."
S="$H/stare-kde"
ZOST_CONFIG="chromium google-chrome mozilla kwalletrc user-dirs.dirs user-dirs.locale pulse pipewire wireplumber systemd"
ZOST_SHARE="fnf-rewritten love kwalletd keyrings applications flatpak Trash"
nalezy() { case " $2 " in *" $1 "*) return 0;; esac; return 1; }

if [ "${3:-}" != robota ]; then
  T="${1:-reset}"
  case "$T" in
    reset) [ -e "$S" ] && die "Folder $S już jest. Zmień mu nazwę albo go usuń i uruchom jeszcze raz."
      echo "Zostanie: konto $U, hasło, profilowe, Twoje pliki, Chromium, FNF, WiFi, Bluetooth."
      echo "Do $S trafią: wygląd, motywy, tapety, paski i ustawienia programów KDE.";;
    cofnij) [ -d "$S/config" ] || die "Nie ma czego przywracać."; echo "Wróci poprzedni wygląd.";;
    *) die "Użyj: sudo bash reset-kde.sh [cofnij]";;
  esac
  echo "Pulpit się zamknie. Zapisz otwarte rzeczy!"
  read -r -p "Wpisz TAK: " a; [ "$a" = TAK ] || die "Przerwano. Nic nie zmieniłem."
  install -m 700 "$0" /usr/local/sbin/h96-reset-kde || die "Brak dostępu."
  systemd-run --quiet --collect --unit=h96-reset-kde /bin/bash /usr/local/sbin/h96-reset-kde "$T" "$U" robota || die "Nie udało się uruchomić."
  echo "Za chwilę pojawi się logowanie."; exit 0
fi

# --- właściwa robota, poza sesją użytkownika ---
sleep 2
systemctl stop display-manager
loginctl terminate-user "$U" 2>/dev/null
sleep 5
if [ "$1" = cofnij ]; then
  N="$H/po-resecie-$(date +%H%M%S)"; mkdir -p "$N"
  for d in config share dom; do
    case $d in config) C="$H/.config";; share) C="$H/.local/share";; dom) C="$H";; esac
    [ -d "$S/$d" ] || continue
    mkdir -p "$N/$d"
    find "$S/$d" -mindepth 1 -maxdepth 1 -print0 | while IFS= read -r -d '' f; do
      n=${f##*/}; [ -e "$C/$n" ] && mv "$C/$n" "$N/$d/"; mv "$f" "$C/"
    done
  done
  mv "$S" "$N/puste"
  chown "$U:" "$N"
else
  mkdir -p "$S/config" "$S/share" "$S/dom" "$S/tapety"
  find "$H/.config" -mindepth 1 -maxdepth 1 -print0 | while IFS= read -r -d '' f; do
    nalezy "${f##*/}" "$ZOST_CONFIG" || mv "$f" "$S/config/"
  done
  find "$H/.local/share" -mindepth 1 -maxdepth 1 -print0 | while IFS= read -r -d '' f; do
    nalezy "${f##*/}" "$ZOST_SHARE" || mv "$f" "$S/share/"
  done
  for f in .themes .icons .gtkrc-2.0 .Xresources .kde .kde4; do [ -e "$H/$f" ] && mv "$H/$f" "$S/dom/"; done
  for d in "$H/Obrazy" "$H/Pobrane"; do
    [ -d "$d" ] && find "$d" -maxdepth 1 -type f \( -iname 'tapeta*' -o -iname 'wallpaper*' \) -exec mv -n {} "$S/tapety/" \;
  done
  chown "$U:" "$S" "$S"/*
fi
sync
systemctl start display-manager
