#!/bin/bash
# Dźwięk na H96 Pro+ (S912) w Armbianie. Uruchamiać jako zwykły użytkownik (bez sudo).
#   bash dzwiek.sh          dźwięk przez HDMI
#   bash dzwiek.sh av       dźwięk przez gniazdo AV (jack)
#   bash dzwiek.sh info     tylko raport
set -u
TRYB="${1:-hdmi}"
die() { printf '\n❌ %s\n' "$*" >&2; exit 1; }
say() { printf '\n▶ %s\n' "$*"; }
case "$TRYB" in hdmi|av|info) ;; *) die "Użyj: bash dzwiek.sh [hdmi|av|info]";; esac
[ "$(id -u)" != 0 ] || die "Uruchom bez sudo."
command -v amixer >/dev/null && command -v speaker-test >/dev/null || { sudo apt-get update && sudo apt-get install -y alsa-utils; } || die "Brak alsa-utils."
sudo -v || die "Potrzebne hasło."

# karta z przełącznikiem Amlogica, niezależnie od numeru i nazwy
K=""
for d in /proc/asound/card[0-9]*; do
  [ -d "$d" ] || continue
  n=${d##*card}
  sudo amixer -c "$n" controls 2>/dev/null | grep -q "AIU HDMI CTRL SRC" && { K="$n"; break; }
done
[ -n "$K" ] || die "Nie znalazłem karty dźwiękowej. Wyślij mi wynik: aplay -l"
ID=$(cat "/proc/asound/card$K/id")
echo "Karta: $K ($ID)"

raport() {
  say "Raport"
  sudo amixer -c "$K" contents | grep -A3 -E "AIU|ACODEC|PCM Playback" | grep -E "name=|: values=|Item" | sed "s/numid=[0-9]*,iface=//"
  sudo dmesg | grep -iE "hdmi-audio|ASoC|gx-sound" | tail -6
}
[ "$TRYB" = info ] && { raport; exit 0; }

UST=/usr/local/sbin/h96-dzwiek
sudo tee "$UST" >/dev/null <<'P'
#!/bin/bash
# $1 = hdmi | av
K=""
for i in $(seq 1 20); do
  for d in /proc/asound/card[0-9]*; do
    n=${d##*card}
    amixer -c "$n" controls 2>/dev/null | grep -q "AIU HDMI CTRL SRC" && { K="$n"; break 2; }
  done
  sleep 1
done
[ -n "$K" ] || exit 1
u() { amixer -q -c "$K" cset name="$1" "$2" 2>/dev/null; }
jest() { amixer -c "$K" controls | grep -q "name='$1'"; }
wl() { for c in "$@"; do jest "$c" && u "$c" on; done; }
u "AIU SPDIF SRC SEL" SPDIF
if [ "$1" = av ]; then
  u "AIU HDMI CTRL SRC" DISABLED
  u "AIU ACODEC SRC" I2S || exit 1
  u "AIU ACODEC I2S Lane Select" 0
  wl "AIU ACODEC OUT EN Switch" "ACODEC Playback Switch" "PCM Playback Switch"
  jest "ACODEC Playback Mute" && u "ACODEC Playback Mute" off
  for c in "ACODEC Playback Volume" "PCM Playback Volume"; do jest "$c" && u "$c" 75%; done
else
  jest "AIU ACODEC OUT EN Switch" && u "AIU ACODEC OUT EN Switch" off
  u "AIU ACODEC SRC" DISABLED
  u "AIU HDMI CTRL SRC" I2S || exit 1
fi
exit 0
P
sudo chmod 755 "$UST"

SRV="pipewire.socket pipewire-pulse.socket pipewire pipewire-pulse wireplumber"
wznow() { systemctl --user start $SRV 2>/dev/null; }
trap wznow EXIT
say "Zatrzymuję na chwilę dźwięk systemu..."
systemctl --user stop $SRV 2>/dev/null
command -v pulseaudio >/dev/null && pulseaudio -k 2>/dev/null
sleep 2
say "Ustawiam wyjście: $TRYB"
sudo "$UST" "$TRYB" || { raport; die "Nie udało się ustawić przełączników. Wyślij mi ten tekst."; }

say "Test: powinno być słychać głos (lewy i prawy). Ustaw głośniki CICHO."
sudo dmesg -C
if ! sudo timeout 25 speaker-test -D "plughw:$K,0" -c 2 -r 48000 -t wav -l 2 > /tmp/h96-test.txt 2>&1; then
  tail -5 /tmp/h96-test.txt; raport
  die "Test się nie powiódł. Wyślij mi ten tekst."
fi
read -r -p "Słychać? (t/n): " a
if [ "$a" != t ]; then
  raport
  die "Cisza. Sprawdź głośniki i wyślij mi ten tekst. Możesz spróbować: bash dzwiek.sh av"
fi

sudo tee /etc/systemd/system/h96-dzwiek.service >/dev/null <<P
[Unit]
Description=Ustawienia dzwieku H96 Pro+
After=sound.target alsa-restore.service
Before=display-manager.service

[Service]
Type=oneshot
ExecStart=$UST $TRYB

[Install]
WantedBy=multi-user.target
P
sudo systemctl daemon-reload && sudo systemctl enable h96-dzwiek.service || die "Nie udało się zapisać na stałe."
wznow; trap - EXIT
printf '\n✅ Dźwięk działa i włączy się sam po każdym starcie.\n   Głośność zmienisz ikoną głośnika na pasku.\n'
