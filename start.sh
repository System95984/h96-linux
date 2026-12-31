#!/data/data/com.termux/files/usr/bin/bash
# H96 Pro+ (S912): naprawia start Armbiana z karty / pendrive'a i uruchamia go. Uruchamiać w Termuxie NA BOXIE (root).
#   bash start.sh          DTB q200 (domyślny)
#   bash start.sh q201     inny DTB, gdy q200 nie działa
UB_URL="https://raw.githubusercontent.com/armbian/build/77c6b5db09a0a75ea2a9d89c9754f43b661b8033/config/optional/boards/aml-s9xx-box/_packages/bsp-cli/boot/u-boot-s905x-s912"
UB_SHA="207cdbe16145bea4602d62cde4c5e1083f30c5742beef714bec259d15c94545c"
set -u
DTB="meson-gxm-${1:-q200}.dtb"
DIR="$HOME/h96"; LOG="$DIR/raport.txt"
die() { printf '\n❌ %s\n' "$*"; exit 1; }
case "${1:-q200}" in *[!a-z0-9-]*) die "Zła nazwa DTB.";; esac
mkdir -p "$DIR" && cd "$DIR" || exit 1
exec > >(tee "$LOG") 2>&1

echo id > id.sh; MODE=""
for m in "-c" "0" "root"; do
  if [ "$m" = "-c" ]; then o=$(su -c "sh $DIR/id.sh" </dev/null 2>/dev/null); else o=$(su "$m" sh "$DIR/id.sh" </dev/null 2>/dev/null); fi
  case "$o" in *uid=0*) MODE="$m"; break;; esac
done
[ -n "$MODE" ] || die "Termux nie dostał roota."
root() { if [ "$MODE" = "-c" ]; then su -c "sh $DIR/$1" </dev/null; else su "$MODE" sh "$DIR/$1" </dev/null; fi; }

echo "▶ Sprawdzam plik startowy (u-boot dla S912)..."
sum() { sha256sum "$1" 2>/dev/null | cut -d' ' -f1; }
[ "$(sum u-boot.ext)" = "$UB_SHA" ] || curl -fsSL --retry 3 -o u-boot.ext "$UB_URL" || die "Nie udało się pobrać u-boota. Sprawdź internet."
[ "$(sum u-boot.ext)" = "$UB_SHA" ] || die "Pobrany u-boot jest uszkodzony. Uruchom jeszcze raz."

{ echo "DTB=$DTB"; echo "SRC=$DIR/u-boot.ext"; cat <<'D'
PATH=/system/bin:/system/xbin:$PATH
B=/data/local/tmp/h96boot
for v in $(sm list-volumes public 2>/dev/null | while read a b; do echo $a; done); do sm unmount $v; done
mkdir -p $B; found=0
echo "Box: $(getprop ro.product.model), Android $(getprop ro.build.version.release)"
for b in /sys/block/sd* /sys/block/mmcblk*; do
  [ -e "$b/size" ] || continue
  n=${b##*/}; p=""
  case "$n" in *boot*|*rpmb*) continue;; esac
  case "$n" in
    sd*) case "$(readlink -f $b 2>/dev/null || readlink $b)" in */usb[0-9]*/*) p=${n}1;; esac;;
    mmcblk*) [ "$(cat $b/device/type 2>/dev/null)" = SD ] && p=${n}p1;;
  esac
  [ -n "$p" ] || continue
  echo "Nosnik: /dev/block/$p"
  mount -t vfat -o rw /dev/block/$p $B || { echo "  nie moge otworzyc partycji startowej"; continue; }
  if [ ! -f $B/extlinux/extlinux.conf ]; then echo "  to nie jest Armbian"; umount $B; continue; fi
  found=1; ok=1
  echo "  Pliki na nosniku:"; ls $B
  for f in aml_autoscript s905_autoscript Image uInitrd dtb/amlogic/$DTB; do
    if [ -f $B/$f ]; then echo "  jest:  $f"; else echo "  BRAK:  $f"; ok=0; fi
  done
  if [ -f $B/u-boot.ext ]; then echo "  jest:  u-boot.ext"; else echo "  brak:  u-boot.ext (naprawiam)"; fi
  cat $SRC > $B/u-boot.ext && cmp $SRC $B/u-boot.ext && echo "  OK:    u-boot.ext" || ok=0
  if [ -f $B/dtb/amlogic/$DTB ]; then
    out=""; done_=0
    while IFS= read -r l || [ -n "$l" ]; do
      set -f; set -- $l; set +f
      case "${1:-}" in
        ""|"#"*|fdt|FDT|fdtdir|FDTDIR) continue;;
        append|APPEND) [ $done_ = 0 ] && out="$out  fdt /dtb/amlogic/$DTB
"; done_=1;;
      esac
      out="$out$l
"
    done < $B/extlinux/extlinux.conf
    [ $done_ = 1 ] && printf '%s' "$out" > $B/extlinux/extlinux.conf || ok=0
  fi
  echo "  --- extlinux.conf ---"; cat $B/extlinux/extlinux.conf; echo "  ---------------------"
  sync; umount $B
  [ $ok = 1 ] && echo "WYNIK=OK" || echo "WYNIK=BRAKI"
done
[ $found = 1 ] || echo "WYNIK=NIEMA"
D
} > fix.sh
echo "▶ Sprawdzam i naprawiam nośnik..."
R=$(root fix.sh 2>&1 | tr -d '\r'); echo "$R"
case "$R" in
  *WYNIK=OK*) ;;
  *WYNIK=BRAKI*) die "Na nośniku czegoś brakuje. Wyślij mi cały ten tekst.";;
  *) die "Nie znalazłem Armbiana na nośniku. Wyślij mi cały ten tekst.";;
esac
printf '\n✅ Nośnik naprawiony. Box uruchomi się teraz ponownie i spróbuje włączyć Linuxa.\n'
printf '   Podłącz klawiaturę USB. Zostaw tylko JEDEN pendrive. Pierwszy start trwa do 5 minut.\n'
read -r -p "Enter = restart, Ctrl+C = jeszcze nie: " _ || exit 0
echo "PATH=/system/bin:/system/xbin:\$PATH; sync; reboot update" > re.sh
root re.sh
