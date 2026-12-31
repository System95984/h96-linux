#!/bin/bash
# Bluetooth (Qualcomm QCA9377) na H96 Pro+ (S912) w Armbianie.
#   sudo bash bluetooth.sh          włącz (potem restart)
#   sudo bash bluetooth.sh test     sprawdź po restarcie
#   sudo bash bluetooth.sh cofnij   przywróć poprzedni DTB
set -u
D=/boot/dtb/amlogic/meson-gxm-q200.dtb
KOPIA=/boot/q200-przed-bt.dtb
FW=https://raw.githubusercontent.com/maz-1/h96-pro-plus-armbian-stuff/74d5bd7258a0909cac7fef1674da80531445586e/lib-firmware/qca
die() { printf '\n❌ %s\n' "$*" >&2; exit 1; }
say() { printf '\n▶ %s\n' "$*"; }
[ "$(id -u)" = 0 ] || die "Uruchom przez sudo."
[ -f "$D" ] || die "Brak $D"

if [ "${1:-}" = cofnij ]; then
  [ -f "$KOPIA" ] || die "Nie ma kopii."
  cp "$KOPIA" "$D" && cmp -s "$KOPIA" "$D" && sync || die "Nie udało się przywrócić."
  echo "✅ Przywrócono. Wpisz: sudo reboot"; exit 0
fi
if [ "${1:-}" = test ]; then
  systemctl start bluetooth 2>/dev/null; rfkill unblock bluetooth 2>/dev/null; sleep 3
  echo "== adapter"; L=$(timeout 5 bluetoothctl list 2>/dev/null | grep Controller); echo "${L:-brak}"
  echo "== log"; dmesg | grep -iE 'bluetooth|qca|hci' | tail -20
  [ -n "$L" ] && printf '\n✅ Bluetooth działa. Sparuj urządzenie ikoną Bluetooth na pasku.\n' || die "Adaptera nie ma. Wyślij mi cały ten tekst."
  exit 0
fi

say "Instaluję pakiety..."
P="device-tree-compiler bluez libspa-0.2-bluetooth"
command -v plasmashell >/dev/null && P="$P bluedevil"
apt-get update -qq; apt-get install -y $P || die "Nie udało się zainstalować pakietów."

say "Pobieram firmware Bluetooth..."
W=$(mktemp -d); cd "$W" || exit 1
for f in rampatch_00230302.bin nvm_00230302.bin; do curl -fsSLO "$FW/$f" || die "Nie udało się pobrać $f"; done
sha256sum -c --quiet <<'S' || die "Zła suma kontrolna firmware."
f0f8003b8f8fd1920ba34d37059e9d1d01fafea1b8a949daeb82d3a72829ec8d  rampatch_00230302.bin
3a9a4722065da671c27adb3a8eaa6c93df4787ddde490b0a2f992cc7cd19cc2b  nvm_00230302.bin
S
mkdir -p /lib/firmware/qca
for f in *.bin; do ls /lib/firmware/qca/"$f"* >/dev/null 2>&1 || install -m 644 "$f" /lib/firmware/qca/; done

say "Szukam elementów w DTB..."
U=/soc/bus@c1100000/serial@84c0
fdtget "$D" $U compatible >/dev/null 2>&1 || die "Nie znalazłem portu szeregowego Bluetooth."
PIN=""
for p in $(fdtget -l "$D" /soc | grep c8834000); do
  for q in $(fdtget -l "$D" "/soc/$p" | grep '^pinctrl'); do PIN="/soc/$p/$q"; done
done
[ -n "$PIN" ] || die "Nie znalazłem pinctrl."
GPIO=$(fdtget -l "$D" "$PIN" | grep '^bank@' | head -1)
UA=$(fdtget -l "$D" "$PIN" | grep -E '^uart[_-]a(-pins)?$' | head -1)
UC=$(fdtget -l "$D" "$PIN" | grep -E '^uart[_-]a[_-]cts[_-]rts(-pins)?$' | head -1)
CLK=$(fdtget -l "$D" / | grep -E 'wifi32k' | head -1)
[ -n "$GPIO" ] && [ -n "$UA" ] && [ -n "$UC" ] && [ -n "$CLK" ] || die "Brakuje elementu: gpio=$GPIO uart=$UA cts=$UC zegar=$CLK"
echo "  $PIN: $GPIO, $UA, $UC; zegar: $CLK"

# adres Bluetooth = adres WiFi + 1 (używany tylko, gdy chip nie ma własnego)
ADR=""; M=$(cat /sys/class/net/wlan0/address 2>/dev/null)
if [[ "$M" =~ ^([0-9a-f]{2}:){5}[0-9a-f]{2}$ ]]; then
  IFS=: read -r a b c d e f <<< "$M"
  ADR="local-bd-address = [$(printf '%02x' $(( (0x$f + 1) % 256 ))) $e $d $c $b $a];"
fi

say "Buduję nowy DTB..."
dtc -q -I dtb -O dts -o stary.dts "$D" || die "Nie udało się odczytać DTB."
cp stary.dts nowy.dts
fdtget -l "$D" $U | grep -qx bluetooth && printf '\n&{%s} { /delete-node/ bluetooth; };\n' "$U" >> nowy.dts
cat >> nowy.dts <<N

&{$U} {
	status = "okay";
	pinctrl-0 = <&{$PIN/$UA}>, <&{$PIN/$UC}>;
	pinctrl-names = "default";
	uart-has-rtscts;
	bluetooth {
		compatible = "qcom,qca9377-bt";
		enable-gpios = <&{$PIN/$GPIO} 96 0>;
		max-speed = <2000000>;
		clocks = <&{/$CLK}>;
		clock-names = "lpo";
		$ADR
	};
};
N
dtc -q -I dts -O dtb -p 0x1000 -o nowy.dtb nowy.dts || die "Nie udało się zbudować DTB. Nic nie zmieniłem."
[ "$(fdtget nowy.dtb $U status)" = okay ] && [ "$(fdtget nowy.dtb $U/bluetooth compatible)" = qcom,qca9377-bt ] || die "Nowy DTB jest niepoprawny. Nic nie zmieniłem."
N=/soc/apb@d0000000/mmc@70000
[ "$(fdtget -t i nowy.dtb $N max-frequency)" = "$(fdtget -t i "$D" $N max-frequency)" ] || die "Zmieniła się prędkość WiFi. Nic nie zmieniłem."
echo "  WiFi zostaje na: $(fdtget -t i nowy.dtb $N max-frequency)"

[ -f "$KOPIA" ] || cp "$D" "$KOPIA" || die "Nie udało się zrobić kopii."
cp nowy.dtb "$D" && sync && cmp -s nowy.dtb "$D" || { cp "$KOPIA" "$D"; sync; die "Zapis się nie udał, przywróciłem stary plik."; }
systemctl enable bluetooth >/dev/null 2>&1
printf '\n✅ Gotowe. Wpisz: sudo reboot\n   Po restarcie sprawdź: sudo bash %s test\n' "$0"
