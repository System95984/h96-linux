#!/bin/bash
# USUWACZ 3000: czyste, pełne KDE Plasma na H96 Pro+ (Armbian / Debian 13).
#   sudo bash usuwacz3000.sh          wszystko
#   sudo bash usuwacz3000.sh lista    tylko pokaż, co zostałoby usunięte
# Instaluje kde-full, usuwa Xfce i Firefoksa oraz KASUJE stare ustawienia, motywy i tapety.
# Zostają: konto, hasło, profilowe, Twoje pliki, Chromium, FNF, WiFi, Bluetooth i poprawki obrazu.
set -u
export LC_ALL=C.UTF-8 DEBIAN_FRONTEND=noninteractive
die() { printf '\n❌ %s\n' "$*" >&2; exit 1; }
say() { printf '\n▶ %s\n' "$*"; }
[ "$(id -u)" = 0 ] || die "Uruchom przez sudo."
U="${H96_USER:-${SUDO_USER:-}}"
[ -n "$U" ] && [ "$U" != root ] || die "Uruchom przez sudo ze swojego konta."
H=$(getent passwd "$U" | cut -d: -f6)
case "$H" in /home/?*) ;; *) die "Dziwny folder domowy: $H";; esac
[ -d "$H/.config" ] && [ -d "$H/.local/share" ] || die "Nie znalazłem ustawień użytkownika $U."
LOG=/var/log/usuwacz3000.log

# --- czego nie wolno ruszyć ---
CHRON='^(linux-image|linux-dtb|linux-u-boot|armbian-(bsp|config|firmware|plymouth|zsh)|base-files|sudo$|openssh-server|network-manager$|wpasupplicant|iwd$|bluez$|pipewire|wireplumber|lightdm|slick-greeter|sddm$|xserver-xorg|plasma-(desktop|workspace|nm|session|discover)|kwin-|kde-(full|standard|plasma-desktop)$|konsole$|dolphin$|bluedevil$|systemsettings$|powerdevil$|kscreen$|chromium$|flatpak$|love$|git$|initramfs-tools$|plymouth)'
XFCE='^(xfce4|xfwm4|xfdesktop4|xfconf$|thunar|mousepad$|parole$|ristretto$|xfburn$|gtk2-engines-xfce)'
ZOST_CONFIG="chromium google-chrome kwalletrc user-dirs.dirs user-dirs.locale pulse pipewire wireplumber systemd"
ZOST_SHARE="fnf-rewritten love kwalletd keyrings applications flatpak Trash"

zainst() { dpkg-query -W -f='${db:Status-Abbrev} ${Package}\n' | awk '/^[ih]i/{print $2}'; }
jest() { [ "$(dpkg-query -W -f='${db:Status-Abbrev}' "$1" 2>/dev/null | cut -c2)" = i ]; }
nalezy() { case " $2 " in *" $1 "*) return 0;; esac; return 1; }
do_skasowania() {
  local f
  for f in "$H"/.config/* "$H"/.config/.[!.]*; do [ -e "$f" ] && ! nalezy "${f##*/}" "$ZOST_CONFIG" && printf '%s\n' "$f"; done
  for f in "$H"/.local/share/* "$H"/.local/share/.[!.]*; do [ -e "$f" ] && ! nalezy "${f##*/}" "$ZOST_SHARE" && printf '%s\n' "$f"; done
  for f in "$H"/.themes "$H"/.icons "$H"/.gtkrc-2.0 "$H"/.Xresources "$H"/.mozilla "$H"/.cache/mozilla "$H"/.cache/plasma* "$H"/.cache/ksycoca* \
           "$H"/stare-kde "$H"/kde-stare "$H"/pasek-kopia "$H"/pasek.js "$H"/wyglad-kopia.tar.gz \
           "$H"/Obrazy/tapeta* "$H"/Obrazy/wallpaper* "$H"/Pobrane/tapeta* "$H"/Pobrane/wallpaper*; do
    [ -e "$f" ] && printf '%s\n' "$f"
  done
}

# --- część 2: kasowanie ustawień, już poza pulpitem ---
if [ "${1:-}" = robota ]; then
  exec >> "$LOG" 2>&1
  sleep 3
  systemctl stop display-manager
  loginctl terminate-user "$U"
  sleep 5
  do_skasowania | while IFS= read -r f; do
    case "$f" in "$H"/?*) rm -rf -- "$f" && echo "skasowano: $f";; esac
  done
  # logowanie ma otwierać KDE, a nie usunięte Xfce
  SESJA=""
  for s in /usr/share/xsessions/plasmax11 /usr/share/xsessions/plasma /usr/share/wayland-sessions/plasma; do
    [ -f "$s.desktop" ] && { SESJA=${s##*/}; break; }
  done
  if [ -n "$SESJA" ]; then
    A=/var/lib/AccountsService/users/$U
    [ -f "$A" ] && sed -i -E "s/^(X?Session)=.*/\1=$SESJA/" "$A"
    for c in /etc/lightdm/lightdm.conf /etc/lightdm/lightdm.conf.d/*.conf; do
      [ -f "$c" ] && sed -i -E "s/^(user-session|autologin-session)=.*/\1=$SESJA/" "$c"
    done
    [ -f "$H/.dmrc" ] && sed -i "s/^Session=.*/Session=$SESJA/" "$H/.dmrc"
  fi
  sync
  systemctl reboot
  exit 0
fi

case "${1:-}" in ""|lista) ;; *) die "Użyj: sudo bash usuwacz3000.sh [lista]";; esac
echo "=== USUWACZ 3000 ==="
PX=$(zainst | grep -E "$XFCE" | tr '\n' ' ')
PF=$(zainst | grep -E '^firefox(-esr)?(-l10n-.*)?$' | tr '\n' ' ')
say "Programy do usunięcia"; echo "  Xfce: ${PX:-brak}"; echo "  Firefox: ${PF:-brak}"
say "Ustawienia, motywy i tapety do SKASOWANIA na zawsze"; do_skasowania | sed "s#^$H#  ~#"
say "Zostaje"; echo "  konto $U i hasło, profilowe, reszta plików, Chromium, FNF, WiFi, Bluetooth, poprawki obrazu"
[ "${1:-}" = lista ] && exit 0
printf '\n⚠️  Tego nie da się cofnąć. Zapisz otwarte rzeczy. Na końcu box sam się zrestartuje.\n'
read -r -p "Wpisz USUWAM: " a; [ "$a" = USUWAM ] || die "Przerwano. Nic nie zmieniłem."

# --- część 1: programy, jeszcze na działającym pulpicie i internecie ---
apt-mark hold $(zainst | grep -E '^linux-(image|dtb)-') >/dev/null 2>&1
apt-get update || die "Brak internetu albo problem z apt. Nic nie usunąłem."
OPC="-o Dpkg::Options::=--force-confold"
if ! jest kde-full; then
  WOLNE=$(df -Pm / | awk 'NR==2{print $4}')
  [ "$WOLNE" -gt 3000 ] || die "Za mało miejsca na kde-full: $WOLNE MB, potrzeba ok. 3000 MB. Nic nie usunąłem."
  ZLE=$(apt-get -s install kde-full | awk '/^(Remv|Purg)/{print $2}' | grep -E "$CHRON")
  [ -z "$ZLE" ] || die "Instalacja kde-full chce usunąć: $ZLE. Nic nie zmieniłem."
  say "Instaluję pełne KDE (to może długo potrwać)..."
  apt-get install -y $OPC kde-full || die "Nie udało się zainstalować kde-full. Nic nie usunąłem."
fi
jest kde-full && jest plasma-desktop || die "KDE nie jest w pełni zainstalowane. Nic nie usunąłem."
# ważne rzeczy oznaczam jako potrzebne, żeby autoremove ich nie ruszył
apt-mark manual $(zainst | grep -E "$CHRON") >/dev/null 2>&1

usun() { # nazwa, polecenie apt...
  local n="$1" l z; shift
  l=$(apt-get -s "$@" 2>/dev/null | awk '/^(Remv|Purg)/{print $2}' | sort -u)
  [ -n "$l" ] || { echo "  $n: nic do usunięcia"; return 0; }
  z=$(echo "$l" | grep -E "$CHRON" | tr '\n' ' ')
  if [ -n "$z" ]; then echo "  ⚠️ Pomijam ($n), bo usunęłoby też: $z"; return 0; fi
  say "Usuwam: $n ($(echo "$l" | wc -l) pakietów)"
  apt-get -y $OPC "$@" || echo "  ⚠️ Nie udało się: $n"
}
[ -n "$PF" ] && usun "Firefox" purge $PF
[ -n "$PX" ] && usun "Xfce" purge $PX
usun "niepotrzebne pakiety" --purge autoremove
apt-get clean

# --- kontrola przed wejściem w część 2 ---
for p in kde-full plasma-desktop network-manager; do jest "$p" || die "Brakuje pakietu $p! Nie restartuj i wyślij mi ten tekst."; done
systemctl cat display-manager >/dev/null 2>&1 || die "Nie ma ekranu logowania! Nie restartuj. Wpisz: sudo apt install lightdm lightdm-gtk-greeter"
ls /usr/share/xsessions/plasma*.desktop /usr/share/wayland-sessions/plasma*.desktop >/dev/null 2>&1 || echo "Uwaga: sprawdź sesję przy logowaniu."
install -m 700 "$0" /usr/local/sbin/usuwacz3000 || die "Brak dostępu."
systemd-run --quiet --collect --unit=usuwacz3000 --setenv=H96_USER="$U" /bin/bash /usr/local/sbin/usuwacz3000 robota || die "Nie udało się uruchomić ostatniej części."
printf '\n✅ Programy gotowe. Teraz pulpit się zamknie, ustawienia zostaną skasowane i box się zrestartuje.\n'
