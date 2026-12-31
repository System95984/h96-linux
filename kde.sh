#!/bin/bash
# Ustawia KDE Plasma jako domyślny pulpit na ekranie logowania (LightDM).
#   sudo bash kde.sh            X11 (zalecane na H96 Pro+)
#   sudo bash kde.sh wayland    Wayland
set -u
die() { printf '\n❌ %s\n' "$*" >&2; exit 1; }
[ "$(id -u)" = 0 ] || die "Uruchom przez sudo: sudo bash kde.sh"
U="${SUDO_USER:-}"
[ -n "$U" ] && [ "$U" != root ] || U=$(getent passwd 1000 | cut -d: -f1)
[ -n "$U" ] || die "Nie znalazłem użytkownika."

X="/usr/share/xsessions/plasma*.desktop"; W="/usr/share/wayland-sessions/plasma*.desktop"
case "${1:-x11}" in x11) L="$X $W";; wayland) L="$W $X";; *) die "Użyj: sudo bash kde.sh [x11|wayland]";; esac
S=""; PLIK=""
for f in $L; do
  case "$f" in *mobile*|*bigscreen*) continue;; esac
  [ -f "$f" ] && { S=$(basename "$f" .desktop); PLIK="$f"; break; }
done
[ -n "$S" ] || die "KDE nie jest zainstalowane. Wpisz: sudo apt install kde-full"

if ! command -v lightdm >/dev/null && [ ! -x /usr/sbin/lightdm ]; then
  echo "▶ Instaluję ekran logowania..."
  DEBIAN_FRONTEND=noninteractive apt-get install -y lightdm lightdm-gtk-greeter || die "Nie udało się zainstalować LightDM."
fi

K=/etc/lightdm/lightdm.conf.d
mkdir -p "$K"
printf '[Seat:*]\nuser-session=%s\n' "$S" > "$K/99-kde.conf" || die "Nie udało się zapisać ustawień."
for c in /etc/lightdm/lightdm.conf "$K"/*.conf; do
  [ -f "$c" ] && sed -i -E "s/^(user-session|autologin-session)=.*/\1=$S/" "$c"
done
P=/org/freedesktop/Accounts/User$(id -u "$U")
for m in SetXSession SetSession; do
  busctl call org.freedesktop.Accounts "$P" org.freedesktop.Accounts.User $m s "$S" 2>/dev/null
done
H=$(getent passwd "$U" | cut -d: -f6)
[ -f "$H/.dmrc" ] && sed -i "s/^Session=.*/Session=$S/" "$H/.dmrc"

echo /usr/sbin/lightdm > /etc/X11/default-display-manager
systemctl list-unit-files sddm.service 2>/dev/null | grep -q enabled && systemctl disable sddm
systemctl enable --force lightdm 2>/dev/null || ln -sf /usr/lib/systemd/system/lightdm.service /etc/systemd/system/display-manager.service
systemctl set-default graphical.target >/dev/null 2>&1
[ -e /etc/systemd/system/display-manager.service ] || die "Ekran logowania nie jest włączony. Wyślij mi: systemctl status lightdm"
sync
printf '\n✅ Domyślny pulpit dla %s: %s (%s)\n   Wpisz: sudo reboot\n   Potem ustaw ekran na 1920x1080, 60 Hz, skala 100%%.\n' "$U" "$S" "$PLIK"
