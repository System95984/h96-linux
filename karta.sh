#!/bin/bash
# Pliki na karcie microSD, system na pamięci wbudowanej.
#   sudo bash karta.sh          przygotuj kartę i przenieś Dokumenty, Pobrane, Obrazy, Muzykę, Wideo
#   sudo bash karta.sh pendrive to samo, ale na pendrivie USB zamiast karty
#   sudo bash karta.sh info     pokaż, co jest gdzie
#   sudo bash karta.sh cofnij   przenieś pliki z powrotem na pamięć wbudowaną
set -u
export LC_ALL=C.UTF-8
die() { printf '\n❌ %s\n' "$*" >&2; exit 1; }
say() { printf '\n▶ %s\n' "$*"; }
P=/dane

foldery() { # Twoje foldery według ustawień języka
  local k d
  for k in DOCUMENTS DOWNLOAD PICTURES MUSIC VIDEOS; do
    d=$(sed -n "s/^XDG_${k}_DIR=\"\(.*\)\"/\1/p" "$H/.config/user-dirs.dirs" 2>/dev/null | tail -1)
    d=${d/#\$HOME/$H}; d=${d%/}
    case "$d" in "$H"/?*) printf '%s\n' "$d";; esac
  done | sort -u
}
kopiuj() { # skąd dokąd; kopiuje i sprawdza zawartość
  mkdir -p "$2" && rsync -aHAX "$1/" "$2/" || return 1
  [ -z "$(rsync -aHAXcn --itemize-changes "$1/" "$2/" | grep -v '^\.d')" ]
}
mb() { du -sxm "$1" 2>/dev/null | cut -f1; }

main() {
  [ "$(id -u)" = 0 ] || die "Uruchom przez sudo: sudo bash karta.sh"
  U="${SUDO_USER:-}"; [ -n "$U" ] && [ "$U" != root ] || die "Uruchom przez sudo ze swojego konta."
  H=$(getent passwd "$U" | cut -d: -f6)
  case "$H" in /home/?*) ;; *) die "Dziwny folder domowy: $H";; esac
  cd /

  case "${1:-}" in
  info)
    lsblk -o NAME,SIZE,FSTYPE,LABEL,MOUNTPOINTS; echo; df -h / $P 2>/dev/null
    echo; foldery | while IFS= read -r f; do [ -L "$f" ] && echo "karta:  $f" || echo "system: $f"; done; exit 0;;
  cofnij)
    mountpoint -q $P || die "Karta nie jest podłączona."
    WOLNE=$(df -Pm "$H" | awk 'NR==2{print $4}'); ILE=$(mb "$P/$U")
    [ "$WOLNE" -gt $((${ILE:-0} + 1000)) ] || die "Za mało miejsca: pliki zajmują $ILE MB, wolne jest $WOLNE MB."
    foldery | while IFS= read -r f; do
      c="$P/$U/${f##*/}"
      [ -L "$f" ] && [ "$(readlink "$f")" = "$c" ] && [ -d "$c" ] || continue
      kopiuj "$c" "$f.nowy" || { echo "⚠️ Nie udało się: $f (pliki są nadal na karcie)"; continue; }
      rm "$f" && mv "$f.nowy" "$f" && echo "  ✓ $f"
    done
    echo "✅ Gotowe. Kopia plików została też na karcie."; exit 0;;
  "") TRYB=karta;;
  pendrive) TRYB=pendrive;;
  *) die "Użyj: sudo bash karta.sh [pendrive|info|cofnij]";;
  esac

  command -v rsync >/dev/null && command -v sfdisk >/dev/null || apt-get install -y rsync fdisk || die "Nie udało się doinstalować rsync."
  [ -n "$(foldery)" ] || die "Nie znalazłem folderów użytkownika. Wpisz: xdg-user-dirs-update"

  if mountpoint -q $P && [ $TRYB = pendrive ]; then
    n=$(basename "$(findmnt -no SOURCE $P)")
    case "$(readlink -f "/sys/class/block/$n")" in */usb*) ;; *)
      die "Używasz już innego nośnika ($n). Najpierw: sudo bash karta.sh cofnij, potem wyłącz boxa, wyjmij kartę i spróbuj ponownie.";; esac
  fi
  if ! mountpoint -q $P; then
    # tylko prawdziwa karta SD (nie eMMC, nie dysk systemowy)
    SYS=$(lsblk -nrso NAME "$(findmnt -no SOURCE /)" | tail -1)
    K=""; ILE=0
    if [ $TRYB = pendrive ]; then
      for d in /sys/block/sd*; do
        n=${d##*/}
        case "$(readlink -f "$d")" in */usb*) ;; *) continue;; esac
        [ "$(cat "$d/size")" -gt 0 ] && [ "$n" != "$SYS" ] || continue
        K=$n; ILE=$((ILE + 1))
      done
    else
      for d in /sys/block/mmcblk*; do
        n=${d##*/}
        [ -f "$d/device/type" ] && [ "$(cat "$d/device/type")" = SD ] && [ "$n" != "$SYS" ] || continue
        K=$n; ILE=$((ILE + 1))
      done
    fi
    [ -n "${KARTA_TEST:-}" ] && { K=$KARTA_TEST; ILE=1; }
    [ $ILE = 1 ] || die "Szukam: $TRYB. Znalazłem: $ILE, a ma być dokładnie 1. Podłącz ten właściwy, odłącz inne i spróbuj ponownie."
    if lsblk -nro MOUNTPOINTS "/dev/$K" | grep -qE '^(/|/boot.*)$'; then die "Na tym nośniku jest działający system! Nic nie zrobiłem."; fi

    D=""
    for x in $(lsblk -nrpo NAME "/dev/$K"); do
      [ "$(blkid -p -s LABEL -o value "$x" 2>/dev/null)" = dane ] && { D=$x; break; }
    done
    if [ -n "$D" ]; then
      say "Ten nośnik jest już przygotowany, nie formatuję go."
    else
      say "Znalazłem ($TRYB):"; lsblk -o NAME,SIZE,FSTYPE,LABEL,MODEL "/dev/$K"
      printf '\n⚠️  WSZYSTKO na tym nośniku zostanie skasowane!\n'
      read -r -p "Wpisz FORMATUJ: " a; [ "$a" = FORMATUJ ] || die "Przerwano. Nic nie zmieniłem."
      lsblk -nrpo NAME,MOUNTPOINTS "/dev/$K" | awk '$2!=""{print $1}' | while read -r x; do umount "$x" || exit 1; done || die "Karta jest używana. Zamknij jej okna i spróbuj ponownie."
      wipefs -aq "/dev/$K" && echo 'label: gpt
,,L' | sfdisk -q "/dev/$K" || die "Nie udało się podzielić karty. Może ma blokadę zapisu?"
      partprobe "/dev/$K" 2>/dev/null; udevadm settle 2>/dev/null; sleep 2
      case "$K" in *[0-9]) D=/dev/${K}p1;; *) D=/dev/${K}1;; esac
      [ -b "$D" ] || die "Nie widzę partycji na karcie. Wyjmij kartę, włóż i spróbuj ponownie."
      mkfs.ext4 -q -F -m 0 -L dane "$D" || die "Nie udało się sformatować karty."
    fi
    ID=$(blkid -p -s UUID -o value "$D"); [ -n "$ID" ] || die "Nie mogę odczytać karty."
    [ -f /etc/fstab.przed-karta ] || cp /etc/fstab /etc/fstab.przed-karta
    sed -i "\#[[:space:]]$P[[:space:]]#d" /etc/fstab
    # nofail: bez karty box i tak się uruchomi
    echo "UUID=$ID $P ext4 defaults,noatime,nofail,x-systemd.device-timeout=10s 0 2" >> /etc/fstab
    mkdir -p $P; systemctl daemon-reload 2>/dev/null
    lsblk -nro MOUNTPOINTS "$D" | grep -q . && umount "$D"
    mount $P || die "Nie udało się podłączyć karty."
  fi
  install -d -o "$U" -g "$(id -g "$U")" -m 700 "$P/$U"

  say "Przenoszę foldery (każdy plik jest sprawdzany)..."
  foldery | while IFS= read -r f; do
    c="$P/$U/${f##*/}"
    if [ -L "$f" ]; then echo "  już na karcie: $f"; continue; fi
    if mountpoint -q "$f"; then echo "  ⚠️ Pomijam $f"; continue; fi
    if [ -d "$f" ]; then
      ILE=$(mb "$f"); WOLNE=$(df -Pm $P | awk 'NR==2{print $4}')
      [ "$WOLNE" -gt $((ILE + 200)) ] || { echo "  ⚠️ Nie zmieści się: $f"; continue; }
      kopiuj "$f" "$c" || { echo "  ⚠️ Kopiowanie nie wyszło: $f (zostaje na miejscu)"; continue; }
      mv "$f" "$f.stare" && ln -s "$c" "$f" && rm -rf -- "$f.stare"
    else
      install -d -o "$U" -g "$(id -g "$U")" "$c"; ln -s "$c" "$f"
    fi
    chown -h "$U:$(id -gn "$U")" "$f"; echo "  ✓ $f"
  done
  sync
  printf '\n✅ Gotowe! Pliki są na nośniku, system na pamięci wbudowanej.\n'
  df -h / $P
  printf '\nNie wyjmuj nośnika przy włączonym boxie. Zrób teraz: sudo reboot\n'
}
main "$@"; exit
