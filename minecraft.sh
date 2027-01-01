#!/bin/bash
# Instaluje Prism Launcher (Minecraft) z Flathuba na nośniku USB lub karcie i robi skróty.
#   sudo bash minecraft.sh         zainstaluj
#   sudo bash minecraft.sh usun    usuń launcher (światy zostają)
# Wymaga przygotowanego nośnika: sudo bash karta.sh pendrive
set -u
die() { printf '\n❌ %s\n' "$*" >&2; exit 1; }
say() { printf '\n▶ %s\n' "$*"; }
ID=org.prismlauncher.PrismLauncher
DOK=/usr/local/share/s95/pasek/dok.json
dok() { # dodaj|usun ikonę w doku System95984 Desktop
  [ -f "$DOK" ] && command -v python3 >/dev/null || return 0
  python3 - "$DOK" "$1" "${2:-}" <<'P'
import json,sys
p,co,ik=sys.argv[1:]
d=json.load(open(p)); m=d["group/dok"]["modules"]; k="image#minecraft"
if k in m: m.remove(k)
d.pop(k,None)
if co=="dodaj":
    m.insert(m.index("image#fnf") if "image#fnf" in m else len(m)-1,k)
    d[k]={"path":ik,"size":46,"interval":86400,"tooltip":True,"on-click":"s95-minecraft"}
json.dump(d,open(p,"w"),indent=1,ensure_ascii=False)
P
}
main() {
  [ "$(id -u)" = 0 ] || die "Uruchom przez sudo: sudo bash minecraft.sh"
  U="${SUDO_USER:-}"; [ -n "$U" ] && [ "$U" != root ] || die "Uruchom przez sudo ze swojego konta."
  H=$(getent passwd "$U" | cut -d: -f6); G=$(id -gn "$U")
  PUL=$(sed -n 's/^XDG_DESKTOP_DIR="\(.*\)"/\1/p' "$H/.config/user-dirs.dirs" 2>/dev/null | tail -1); PUL=${PUL/#\$HOME/$H}; PUL=${PUL%/}
  case "$PUL" in "$H"/?*) ;; *) PUL="$H/Pulpit";; esac
  TU=$(cd "$(dirname "$0")" && pwd)
  case "${1:-}" in
    "") ;;
    usun) flatpak uninstall --system -y $ID; rm -f "$PUL/Minecraft.desktop" /usr/local/bin/s95-minecraft; dok usun; echo "✅ Usunięto. Światy zostały w ~/.var/app/$ID"; exit 0;;
    *) die "Użyj: sudo bash minecraft.sh [usun]";;
  esac

  mountpoint -q /dane || die "Nie ma nośnika. Najpierw: sudo bash karta.sh pendrive"
  if ! command -v flatpak >/dev/null; then
    say "Instaluję Flatpak..."; apt-get update && apt-get install -y flatpak || die "Nie udało się zainstalować Flatpaka."
  fi
  mkdir -p /var/lib/flatpak
  if ! mountpoint -q /var/lib/flatpak || ! mountpoint -q "$H/.var/app"; then
    K="$TU/karta.sh"
    [ -f "$K" ] && grep -q 'karta.sh programy' "$K" || die "Obok musi leżeć nowy karta.sh (z opcją programy)."
    bash "$K" programy || die "Nie udało się przenieść Flatpaka na nośnik."
    mountpoint -q /var/lib/flatpak && mountpoint -q "$H/.var/app" || die "Flatpak nie jest na nośniku. Wyślij mi ten tekst."
  fi
  WOLNE=$(df -Pm /dane | awk 'NR==2{print $4}')
  [ "$WOLNE" -gt 4000 ] || die "Za mało miejsca na nośniku: $WOLNE MB, potrzeba ok. 4000 MB."

  say "Pobieram Prism Launcher z Flathuba (na pendrivie to potrwa)..."
  flatpak remote-add --system --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo || die "Nie mogę połączyć się z Flathubem."
  flatpak install --system -y --noninteractive --or-update flathub $ID || die "Instalacja się nie udała. Spróbuj jeszcze raz, pobieranie się wznowi."

  say "Robię skróty..."
  printf '#!/bin/sh\nexec flatpak run %s "$@"\n' $ID > /usr/local/bin/s95-minecraft; chmod 755 /usr/local/bin/s95-minecraft
  E=/var/lib/flatpak/exports/share/icons/hicolor; IK=""
  for s in 256x256 128x128 scalable 512x512 64x64; do
    for x in png svg; do [ -z "$IK" ] && [ -e "$E/$s/apps/$ID.$x" ] && IK="$E/$s/apps/$ID.$x"; done
  done
  mkdir -p "$PUL"; chown "$U:$G" "$PUL"
  cat > "$PUL/Minecraft.desktop" <<D
[Desktop Entry]
Type=Application
Name=Minecraft (Prism Launcher)
Exec=/usr/local/bin/s95-minecraft
Icon=${IK:-$ID}
Categories=Game;
Terminal=false
D
  chown "$U:$G" "$PUL/Minecraft.desktop"; chmod 755 "$PUL/Minecraft.desktop"
  sudo -u "$U" gio set "$PUL/Minecraft.desktop" metadata::trusted true 2>/dev/null
  [ -n "$IK" ] && dok dodaj "$IK"
  sync
  printf '\n✅ Gotowe! Launcher jest na nośniku.\n   KDE i Cinnamon: ikona na pulpicie.\n   System95984 Desktop: ikona w doku (wyloguj się i zaloguj).\n   Terminal: s95-minecraft\n'
  df -h /dane | tail -1
}
main "$@"; exit
