#!/bin/bash
# Pliki na karcie microSD, system na pamięci wbudowanej.
#   sudo bash karta.sh          przygotuj kartę i przenieś Dokumenty, Pobrane, Obrazy, Muzykę, Wideo
#   sudo bash karta.sh pendrive to samo, ale na pendrivie USB zamiast karty
#   sudo bash karta.sh programy przenieś też programy z Discover (Flatpak) i Minecrafta (Prism Launcher)
#   sudo bash karta.sh przesiadka skopiuj wszystko z pendrive'a prosto na kartę SD (oba podłączone)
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
miejsca() { # programy i gry, które potrafią urosnąć: nazwa|ścieżka
  printf '%s\n' "flatpak|/var/lib/flatpak" "flatpak-moje|$H/.local/share/flatpak" "flatpak-dane|$H/.var/app" "prism|$H/.local/share/PrismLauncher"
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
    echo; foldery | while IFS= read -r f; do [ -L "$f" ] && echo "karta:  $f" || echo "system: $f"; done
    miejsca | while IFS='|' read -r n f; do mountpoint -q "$f" && echo "karta:  $f"; done; exit 0;;
  cofnij)
    mountpoint -q $P || die "Karta nie jest podłączona."
    WOLNE=$(df -Pm "$H" | awk 'NR==2{print $4}'); ILE=$(( $(mb "$P/$U") + $(mb $P/programy || true) + 0 ))
    [ "$WOLNE" -gt $((${ILE:-0} + 1000)) ] || die "Za mało miejsca: pliki zajmują $ILE MB, wolne jest $WOLNE MB."
    foldery | while IFS= read -r f; do
      c="$P/$U/${f##*/}"
      [ -L "$f" ] && [ "$(readlink "$f")" = "$c" ] && [ -d "$c" ] || continue
      kopiuj "$c" "$f.nowy" || { echo "⚠️ Nie udało się: $f (pliki są nadal na karcie)"; continue; }
      rm "$f" && mv "$f.nowy" "$f" && echo "  ✓ $f"
    done
    miejsca | while IFS='|' read -r n f; do
      c="$P/programy/$n"; mountpoint -q "$f" || continue
      kopiuj "$c" "$f.nowy" || { echo "⚠️ Nie udało się: $f (jest nadal na nośniku)"; rm -rf -- "$f.nowy"; continue; }
      umount "$f" || { echo "⚠️ $f jest używany. Zamknij programy i powtórz."; rm -rf -- "$f.nowy"; continue; }
      rmdir "$f" && mv "$f.nowy" "$f" && sed -i "\\#^$c #d" /etc/fstab && echo "  ✓ $f"
    done
    echo "✅ Gotowe. Kopia plików została też na karcie."; exit 0;;
  programy)
    mountpoint -q $P || die "Najpierw przygotuj nośnik: sudo bash karta.sh pendrive (albo samo karta.sh dla karty)."
    if pgrep -u "$U" -f 'PrismLauncher|prismlauncher|net.minecraft' >/dev/null || pgrep -x bwrap >/dev/null; then die "Zamknij Minecrafta, Prism Launcher i inne programy z Discover, potem spróbuj ponownie."; fi
    command -v rsync >/dev/null || apt-get install -y rsync || die "Brak rsync."
    mkdir -p $P/programy; chmod 755 $P/programy
    say "Przenoszę programy (może potrwać)..."
    miejsca | while IFS='|' read -r n f; do
      c="$P/programy/$n"
      if mountpoint -q "$f"; then echo "  już na nośniku: $f"; continue; fi
      if [ -L "$f" ]; then echo "  ⚠️ Pomijam skrót: $f"; continue; fi
      if [ ! -d "$f" ]; then
        # jeszcze nie istnieje: przygotuj, żeby od razu zapisywało się na nośnik
        case "$f" in "$H"/*) sudo -u "$U" mkdir -p "$f" || continue;; *) continue;; esac
      fi
      ILE=$(mb "$f"); WOLNE=$(df -Pm $P | awk 'NR==2{print $4}')
      [ "$WOLNE" -gt $((ILE + 500)) ] || { echo "  ⚠️ Nie zmieści się: $f ($ILE MB)"; continue; }
      kopiuj "$f" "$c" || { echo "  ⚠️ Kopiowanie nie wyszło: $f (zostaje na miejscu)"; continue; }
      mv "$f" "$f.stare" && mkdir "$f" && chown --reference="$f.stare" "$f" && chmod --reference="$f.stare" "$f"
      if mount --bind "$c" "$f"; then
        echo "$c $f none bind,nofail,x-systemd.requires-mounts-for=$P 0 0" >> /etc/fstab
        rm -rf -- "$f.stare"; echo "  ✓ $f ($ILE MB)"
      else
        rmdir "$f" && mv "$f.stare" "$f"; echo "  ⚠️ Nie udało się: $f (zostaje na miejscu)"
      fi
    done
    systemctl daemon-reload 2>/dev/null; sync
    printf '\n✅ Gotowe! Te programy i gry zapisują się teraz na nośniku.\n'; df -h / $P; exit 0;;
  przesiadka)
    mountpoint -q $P || die "Nie widzę obecnego nośnika z plikami. Podłącz pendrive i zrestartuj boxa."
    if pgrep -u "$U" -f 'PrismLauncher|prismlauncher|net.minecraft' >/dev/null || pgrep -x bwrap >/dev/null; then die "Zamknij Minecrafta, Prism Launcher i inne programy z Discover, potem spróbuj ponownie."; fi
    STARY=$(findmnt -no SOURCE $P); SD=$(lsblk -nro PKNAME "$STARY" | head -1); SYS=$(lsblk -nrso NAME "$(findmnt -no SOURCE /)" | tail -1)
    K=""; ILE=0
    for d in /sys/block/mmcblk*; do
      n=${d##*/}
      [ -f "$d/device/type" ] && [ "$(cat "$d/device/type")" = SD ] && [ "$n" != "$SYS" ] && [ "$n" != "$SD" ] || continue
      K=$n; ILE=$((ILE + 1))
    done
    [ -n "${KARTA_TEST:-}" ] && { K=$KARTA_TEST; ILE=1; }
    [ $ILE = 1 ] || die "Nie widzę nowej karty w gnieździe boxa (znalazłem: $ILE). Włóż ją i spróbuj ponownie. Pendrive zostaw podłączony."
    [ "/dev/$K" != "$STARY" ] || die "To ten sam nośnik."
    if lsblk -nro MOUNTPOINTS "/dev/$K" | grep -qE '^(/|/boot.*|/dane)$'; then die "Ta karta jest używana przez system! Nic nie zrobiłem."; fi
    ZAJ=$(df -Pm $P | awk 'NR==2{print $3}'); ROZ=$(( $(cat "/sys/block/$K/size") / 2048 ))
    [ "$ROZ" -gt $((ZAJ * 105 / 100 + 500)) ] || die "Karta jest za mała: ma $ROZ MB, a pliki zajmują $ZAJ MB."
    say "Nowa karta:"; lsblk -o NAME,SIZE,FSTYPE,LABEL,MODEL "/dev/$K"
    echo; echo "Do skopiowania z $STARY: $ZAJ MB"
    printf '\n⚠️  WSZYSTKO na nowej karcie zostanie skasowane!\n'
    read -r -p "Wpisz FORMATUJ: " a; [ "$a" = FORMATUJ ] || die "Przerwano. Nic nie zmieniłem."
    command -v rsync >/dev/null && command -v sfdisk >/dev/null || apt-get install -y rsync fdisk || die "Nie udało się doinstalować rsync."
    lsblk -nrpo NAME,MOUNTPOINTS "/dev/$K" | awk '$2!=""{print $1}' | while read -r x; do umount "$x" || exit 1; done || die "Karta jest używana. Zamknij jej okna i spróbuj ponownie."
    D=/dev/${K}p1
    if [ -n "${KARTA_TEST:-}" ]; then D=/dev/$K; else
      wipefs -aq "/dev/$K" && printf 'label: gpt\n,,L\n' | sfdisk -q "/dev/$K" || die "Nie udało się podzielić karty. Może ma blokadę zapisu?"
      partprobe "/dev/$K" 2>/dev/null; udevadm settle 2>/dev/null; sleep 2
      # pulpit mógł sam otworzyć kartę
      lsblk -nro MOUNTPOINTS "$D" 2>/dev/null | grep -q . && umount "$D"
      [ -b "$D" ] || die "Nie widzę partycji na karcie. Wyjmij kartę, włóż i spróbuj ponownie."
    fi
    mkfs.ext4 -q -F -m 0 -L dane "$D" || die "Nie udało się sformatować karty."
    N=$(mktemp -d /run/nowa.XXXX) && mount -o noatime "$D" "$N" || die "Nie udało się podłączyć karty."
    say "Kopiuję $ZAJ MB, to może długo potrwać. Nie wyjmuj niczego..."
    rsync -aHAX --info=progress2 $P/ "$N/" || { umount "$N"; die "Kopiowanie się nie udało. Pliki są nadal na pendrivie i nic się nie zmieniło."; }
    sync; say "Sprawdzam kopię, plik po pliku..."
    if ! kopiuj $P "$N"; then umount "$N"; die "Kopia różni się od oryginału. Pliki są nadal na pendrivie. Zamknij wszystkie programy i spróbuj ponownie."; fi
    NID=$(blkid -p -s UUID -o value "$D"); umount "$N"; rmdir "$N"
    [ -n "$NID" ] || die "Nie mogę odczytać karty."
    cp /etc/fstab /etc/fstab.przed-przesiadka
    sed -i -E "s#^[^[:space:]]+([[:space:]]+$P[[:space:]])#UUID=$NID\\1#" /etc/fstab
    grep -q "^UUID=$NID $P " /etc/fstab || { cp /etc/fstab.przed-przesiadka /etc/fstab; die "Nie udało się zapisać ustawień. Nic się nie zmieniło."; }
    systemctl daemon-reload 2>/dev/null; sync
    printf '\n✅ Skopiowane i sprawdzone! Teraz:\n   1. sudo poweroff\n   2. wyjmij pendrive, kartę zostaw\n   3. włącz boxa\n   Nie zapisuj już nic przed wyłączeniem, bo trafiłoby na stary pendrive.\n'; exit 0;;
  "") TRYB=karta;;
  pendrive) TRYB=pendrive;;
  *) die "Użyj: sudo bash karta.sh [pendrive|przesiadka|programy|info|cofnij]";;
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
