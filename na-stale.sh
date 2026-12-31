#!/bin/bash
# Przenosi działającego Armbiana z pendrive'a do pamięci wewnętrznej H96 Pro+ (S912).
#   sudo bash na-stale.sh           kopia Androida, a potem instalacja (KASUJE ANDROIDA)
#   sudo bash na-stale.sh kopia     tylko kopia Androida
#   sudo bash na-stale.sh android   przywraca Androida z kopii
set -u
KOPIA=/mnt/android-backup          # instalator nie kopiuje /mnt, więc kopia zostaje na pendrivie
die() { printf '\n❌ %s\n' "$*" >&2; exit 1; }
say() { printf '\n▶ %s\n' "$*"; }
[ "$(id -u)" = 0 ] || die "Uruchom przez sudo."
case "${1:-}" in ""|kopia|android) ;; *) die "Nieznana opcja: $1";; esac

# --- sprawdzenia ---
ROOT=$(findmnt -no SOURCE /)
[ "$ROOT" = /dev/sda2 ] || die "Linux musi działać z pendrive'a (/dev/sda2), a działa z: $ROOT"
findmnt -no OPTIONS / | grep -q '^rw' || die "System jest tylko do odczytu, pendrive ma błędy."
EMMC=""; ile=0
for b in /sys/block/mmcblk[0-9]; do
  [ -e "$b/size" ] || continue
  n=${b##*/}
  [ "$(cat "$b/device/type" 2>/dev/null)" = SD ] && die "Wyjmij kartę microSD i uruchom jeszcze raz."
  [ -e "/dev/${n}boot0" ] && { EMMC="$n"; ile=$((ile + 1)); }
done
[ "$ile" = 1 ] || die "Nie rozpoznałem pamięci wewnętrznej (znalezione: $ile)."
grep -q "^/dev/${EMMC}" /proc/mounts && die "Pamięć wewnętrzna jest w użyciu."
MB=$(( $(cat "/sys/block/$EMMC/size") / 2048 ))
echo "Pamięć wewnętrzna: /dev/$EMMC, $((MB / 1024)) GB"
echo "Pendrive: $ROOT"

# --- przywracanie ---
if [ "${1:-}" = android ]; then
  [ -f "$KOPIA/OK" ] && [ -f "$KOPIA/emmc.img.gz" ] || die "Nie ma pełnej kopii Androida w $KOPIA."
  gzip -t "$KOPIA/emmc.img.gz" || die "Kopia jest uszkodzona. Nic nie zmieniłem."
  read -r -p "To skasuje Linuxa w pamięci boxa i wgra Androida. Wpisz ANDROID: " a
  [ "$a" = ANDROID ] || die "Przerwano."
  gzip -dc "$KOPIA/emmc.img.gz" | dd of="/dev/$EMMC" bs=4M conv=fsync status=progress
  [ "${PIPESTATUS[*]}" = "0 0" ] || die "Zapis się nie udał. Nie wyłączaj boxa i napisz do mnie."
  sync; printf '\n✅ Android wrócił. Wpisz: sudo poweroff, a potem wyjmij pendrive.\n'; exit 0
fi

# --- kopia ---
if [ -f "$KOPIA/OK" ]; then
  echo "Kopia Androida już jest: $KOPIA"
else
  if blkid -s LABEL -o value "/dev/${EMMC}p2" 2>/dev/null | grep -q ROOT_EMMC; then
    die "W pamięci boxa jest już Linux, a kopii Androida nie ma."
  fi
  WOLNE=$(df -Pm /mnt | awk 'NR==2{print $4}')
  [ "$WOLNE" -gt $((MB + 1000)) ] || die "Za mało miejsca na pendrivie: $WOLNE MB, potrzeba $((MB + 1000)) MB."
  say "Kopiuję Androida na pendrive (może potrwać ponad godzinę, nie wyłączaj boxa)..."
  mkdir -p "$KOPIA"
  dd if="/dev/${EMMC}boot0" of="$KOPIA/boot0.img" bs=1M status=none || die "Błąd kopii boot0."
  dd if="/dev/${EMMC}boot1" of="$KOPIA/boot1.img" bs=1M status=none || die "Błąd kopii boot1."
  dd if="/dev/$EMMC" bs=4M status=progress | tee >(md5sum > "$KOPIA/md5") | gzip -1 > "$KOPIA/emmc.img.gz"
  [ "${PIPESTATUS[*]}" = "0 0 0" ] || die "Kopia się nie udała. Android jest nietknięty."
  sync; sleep 3
  say "Sprawdzam kopię..."
  M=$(gzip -dc "$KOPIA/emmc.img.gz" | md5sum | cut -d' ' -f1)
  [ -n "$M" ] && [ "$M" = "$(cut -d' ' -f1 "$KOPIA/md5")" ] || die "Kopia jest uszkodzona. Android jest nietknięty."
  touch "$KOPIA/OK"; sync
  echo "Kopia OK: $(du -h "$KOPIA/emmc.img.gz" | cut -f1)"
fi
if [ "${1:-}" = kopia ]; then printf '\n✅ Kopia gotowa. Androida nie ruszałem.\n'; exit 0; fi

# --- instalacja ---
I=/root/install-aml.sh
[ -f "$I" ] || die "Brak $I"
[ -f /boot/u-boot.ext ] && [ -f /boot/emmc_autoscript ] || die "W /boot brakuje u-boot.ext albo emmc_autoscript."
UZYTE=$(( $(df -Pm / | awk 'NR==2{print $3}') - $(du -sm /mnt | cut -f1) ))
[ "$UZYTE" -lt $((MB - 3000)) ] || die "System zajmuje $UZYTE MB i nie zmieści się w pamięci boxa."
printf '\n⚠️  Teraz Android zostanie SKASOWANY z pamięci boxa.\n   Nie odłączaj prądu ani pendrive, dopóki skrypt nie skończy.\n'
read -r -p "Wpisz KASUJ, żeby zainstalować: " a
[ "$a" = KASUJ ] || die "Przerwano. Android jest nietknięty."
say "Instaluję (kilkanaście minut lub dłużej)..."
sync; (cd /root && sh "$I")
sync

# --- sprawdzenie ---
say "Sprawdzam instalację..."
T=$(mktemp -d); zle=0
wynik() { if [ "$2" = 0 ]; then echo "  OK:   $1"; else echo "  BRAK: $1"; zle=1; fi; }
if mount -o ro "/dev/${EMMC}p1" "$T"; then
  cmp -s /boot/u-boot.ext "$T/u-boot.emmc"; wynik "u-boot.emmc" $?
  [ -f "$T/emmc_autoscript" ]; wynik "emmc_autoscript" $?
  cmp -s /boot/Image "$T/Image"; wynik "jądro" $?
  cmp -s /boot/uInitrd "$T/uInitrd"; wynik "initrd" $?
  cmp -s /boot/dtb/amlogic/meson-gxm-q200.dtb "$T/dtb/amlogic/meson-gxm-q200.dtb"; wynik "DTB" $?
  grep -q 'root=LABEL=ROOT_EMMC' "$T/extlinux/extlinux.conf"; wynik "extlinux" $?
  umount "$T"
else zle=1; fi
if mount -o ro "/dev/${EMMC}p2" "$T"; then
  [ -x "$T/usr/lib/systemd/systemd" ]; wynik "system" $?
  grep -q EMMC "$T/etc/fstab"; wynik "fstab" $?
  cmp -s /etc/passwd "$T/etc/passwd"; wynik "użytkownicy" $?
  umount "$T"
else zle=1; fi
[ "$zle" = 0 ] || die "Coś się nie skopiowało. Nie wyjmuj pendrive i wyślij mi cały ten tekst."
printf '\n✅ Linux jest w pamięci boxa.\n   1. Wpisz: sudo poweroff\n   2. Odłącz prąd i wyjmij pendrive.\n   3. Podłącz prąd.\n   Nie kasuj pendrive: jest na nim kopia Androida i ratunkowy Linux.\n'
