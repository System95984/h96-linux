#!/data/data/com.termux/files/usr/bin/bash
# H96 Pro+ (S912): pobiera Armbiana i nagrywa go na kartę microSD / pendrive włożony do boxa.
# Uruchamiać w Termuxie NA BOXIE. Wymaga roota. Pamięci wewnętrznej (Android) nie rusza.
set -u
URL="https://dl.armbian.com/aml-s9xx-box/Trixie_current_xfce"
DTB="/dtb/amlogic/meson-gxm-q200.dtb"
DIR="$HOME/h96"; XZ="$DIR/armbian.img.xz"
die() { printf '\n❌ %s\n' "$*" >&2; exit 1; }
say() { printf '\n▶ %s\n' "$*"; }
mkdir -p "$DIR"; cd "$DIR" || exit 1

# --- root ---
echo 'id' > id.sh
MODE=""
for m in "-c" "0" "root"; do
  if [ "$m" = "-c" ]; then o=$(su -c "sh $DIR/id.sh" </dev/null 2>/dev/null); else o=$(su "$m" sh "$DIR/id.sh" </dev/null 2>/dev/null); fi
  case "$o" in *uid=0*) MODE="$m"; break;; esac
done
[ -n "$MODE" ] || die "Termux nie dostał roota. Bez roota użyj EtchDroida."
root() { if [ "$MODE" = "-c" ]; then su -c "sh $DIR/$1"; else su "$MODE" sh "$DIR/$1"; fi; }

# --- nośnik ---
cat > list.sh <<'D'
PATH=/system/bin:/system/xbin:$PATH
for b in /sys/block/sd* /sys/block/mmcblk*; do
  [ -e "$b/size" ] || continue
  n=${b##*/}; k=""; m=""
  case "$n" in *boot*|*rpmb*) continue;; esac
  case "$n" in
    sd*) case "$(readlink -f $b 2>/dev/null || readlink $b)" in */usb[0-9]*/*) k=pendrive;; esac; m=$(cat $b/device/model 2>/dev/null);;
    mmcblk*) [ "$(cat $b/device/type 2>/dev/null)" = SD ] && k=microSD; m=$(cat $b/device/name 2>/dev/null);;
  esac
  [ -n "$k" ] && echo "DYSK|$n|$(( $(cat $b/size) / 2048 ))|$k|$m"
done
D
cat > umount.sh <<'D'
PATH=/system/bin:/system/xbin:$PATH
for v in $(sm list-volumes public 2>/dev/null | while read a b; do echo $a; done); do sm unmount $v; done
sync
D
disks() { root list.sh </dev/null 2>/dev/null | tr -d '\r'; }
say "Szukam karty lub pendrive'a..."
LIST=()
while IFS= read -r l; do
  case "$l" in DYSK\|*) mb=$(echo "$l" | cut -d'|' -f3); [ "$mb" -ge 7000 ] && [ "$mb" -lt 300000 ] && LIST+=("$l");; esac
done < <(disks)
[ ${#LIST[@]} -gt 0 ] || die "Nie widzę nośnika (min. 8 GB). Włóż kartę microSD albo zmień port USB."
for i in "${!LIST[@]}"; do IFS='|' read -r _ d mb k m <<< "${LIST[$i]}"; echo "  $((i + 1))) $k: $m, $((mb / 1024)) GB ($d)"; done
P=1
if [ ${#LIST[@]} -gt 1 ]; then
  read -r -p "Który? Numer: " P
  case "$P" in ''|*[!0-9]*) die "To nie jest numer.";; esac
  [ "$P" -ge 1 ] && [ "$P" -le ${#LIST[@]} ] || die "Nie ma takiego numeru."
fi
SEL="${LIST[$((P - 1))]}"; IFS='|' read -r _ DEV mb KIND NAME <<< "$SEL"
printf '\n⚠️  WSZYSTKO na tym nośniku zniknie: %s %s, %s GB (%s)\n' "$KIND" "$NAME" "$((mb / 1024))" "$DEV"
read -r -p "Wpisz TAK, żeby pobrać i nagrać: " a
[ "$a" = TAK ] || die "Przerwano. Nic nie skasowano."

# --- narzędzia i pobieranie ---
command -v termux-wake-lock >/dev/null 2>&1 && termux-wake-lock
if ! command -v xz >/dev/null 2>&1 || ! command -v perl >/dev/null 2>&1; then
  say "Instaluję xz i perl..."
  apt-get update -y && apt-get install -y xz-utils perl || die "Nie udało się zainstalować narzędzi."
fi
WANT=$(curl -fsSL --retry 3 "$URL.sha" | awk '{print $1; exit}')
[ ${#WANT} -eq 64 ] || die "Nie udało się pobrać sumy kontrolnej. Sprawdź internet."
hash_of() { sha256sum "$1" | cut -d' ' -f1; }
if [ ! -f "$XZ" ] || [ "$(hash_of "$XZ")" != "$WANT" ]; then
  FREE=$(df -Pk "$DIR" | awk 'NR==2{print $4}')
  [ "$FREE" -gt 1400000 ] || die "Potrzeba ok. 1,4 GB wolnego miejsca na boxie."
  say "Pobieram ok. 1,2 GB..."
  curl -fL --retry 3 -# -o "$XZ" "$URL" || die "Pobieranie przerwane. Uruchom jeszcze raz."
  [ "$(hash_of "$XZ")" = "$WANT" ] || die "Plik jest uszkodzony. Uruchom jeszcze raz."
fi
echo "  Obraz OK."

# --- filtr: rozpakowany strumień -> ustawiony DTB -> suma md5 ---
cat > filtr.pl <<'PERL'
use strict; use warnings; use Digest::MD5;
my ($dtb, $info) = @ARGV; my ($CH, $MAXF, $SKIP) = (4 << 20, 8192, 700 << 20);
binmode STDIN; binmode STDOUT;
my ($buf, $pos, $done, $eof) = ('', 0, 0, 0); my $md = Digest::MD5->new;
while (1) {
  while (!$eof && length($buf) < $CH + $MAXF) {
    my $n = sysread(STDIN, $buf, 1 << 20, length $buf);
    die "read: $!\n" unless defined $n; $eof = 1 unless $n;
  }
  last unless length $buf;
  if (!$done || $pos < $SKIP) {
    my @fix;
    while ($buf =~ /label[ \t]+\S/ig) {
      my $at = $-[0]; last if $at >= $CH;
      my $st = $at - $at % 512; my $txt = substr($buf, $st, $MAXF); $txt =~ s/\0.*//s;
      next if $txt =~ /[^\t\r\n\x20-\x7e]/;
      next unless $txt =~ /^\s*(linux|kernel)\s+\S*image/im && $txt =~ /^\s*append\s/im;
      my @out; my $ins = 0;
      for my $l (split /\r?\n/, $txt) {
        next if $l =~ /^\s*(#|$)/ || $l =~ /^\s*(fdt|fdtdir|devicetree|devicetreedir)\s/i;
        $l =~ s/^\s+//;
        if (!$ins && $l =~ /^append\s/i) { push @out, "FDT $dtb"; $ins = 1 }
        push @out, $l;
      }
      my $new = join("\n", @out) . "\n"; my $pad = length($txt) - length($new);
      if ($pad < 0) { print STDERR "extlinux.conf:\n$txt\n"; next }
      push @fix, [$st, $new . "\n" x $pad];
    }
    for (@fix) { substr($buf, $_->[0], length $_->[1]) = $_->[1]; $done++ }
  }
  my $out = substr($buf, 0, $CH, '');
  $md->add($pos >= $SKIP ? $out : substr($out, $SKIP - $pos)) if $pos + length($out) > $SKIP;
  print STDOUT $out or die "write: $!\n"; $pos += length $out;
  printf STDERR "\r  %d MB", $pos >> 20;
}
close(STDOUT) or die "close: $!\n"; print STDERR "\n";
open(my $f, '>', $info) or die; print $f join(' ', $pos, $done, $md->hexdigest), "\n"; close $f;
PERL

# --- zapis ---
disks | grep -Fqx "$SEL" || die "Nośnik się zmienił. Uruchom jeszcze raz."
echo "PATH=/system/bin:/system/xbin:\$PATH; dd of=/dev/block/$DEV bs=1048576 2>/dev/null; r=\$?; sync; exit \$r" > write.sh
root umount.sh </dev/null >/dev/null 2>&1
: > info
say "Nagrywam. Nie wyłączaj boxa i nie wyjmuj nośnika..."
set -o pipefail
xz -dc "$XZ" | perl filtr.pl "$DTB" "$DIR/info" | root write.sh || die "Zapis się nie udał."
set +o pipefail
[ -s info ] || die "Zapis się nie udał."
read -r SIZE DONE MD5 < info
[ "$SIZE" -gt 1500000000 ] || die "Obraz jest niekompletny."
echo "echo 3 > /proc/sys/vm/drop_caches; PATH=/system/bin:/system/xbin:\$PATH; dd if=/dev/block/$DEV bs=1048576 skip=700 count=$(( (SIZE + 1048575) / 1048576 - 700 )) 2>/dev/null" > read.sh
root umount.sh </dev/null >/dev/null 2>&1
say "Sprawdzam zapis..."
GOT=$(root read.sh </dev/null 2>/dev/null | head -c $((SIZE - 734003200)) | md5sum | cut -d' ' -f1)
[ "$GOT" = "$MD5" ] || die "Zapis się nie zgadza. Spróbuj jeszcze raz albo użyj innego nośnika."
command -v termux-wake-unlock >/dev/null 2>&1 && termux-wake-unlock
[ "$DONE" -gt 0 ] || die "Nagrano, ale nie udało się ustawić DTB. Wyślij mi cały ten tekst."
printf '\n✅ GOTOWE i sprawdzone. Odłącz prąd, zostaw nośnik w boxie,\n   wciśnij reset i podłącz prąd.\n'
