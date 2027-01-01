#!/bin/bash
# Usuwa aplikacje z kategorii menu: Gry, Edukacja, Nauka, Programowanie, Akcesoria.
#   sudo bash usun-aplikacje.sh lista              tylko pokaż listę
#   sudo bash usun-aplikacje.sh                    usuń (najpierw pokaże listę i zapyta)
#   sudo bash usun-aplikacje.sh zostaw ark kate    usuń wszystko oprócz podanych
# Zostają: eksplorator plików, terminal, pulpity (KDE, Cinnamon), logowanie, WiFi, Bluetooth, Chromium.
set -u
export LC_ALL=C.UTF-8 DEBIAN_FRONTEND=noninteractive
die() { printf '\n❌ %s\n' "$*" >&2; exit 1; }

# tego nigdy nie usuwam, nawet jako dodatku do czegoś innego
CHRON='^(linux-image|linux-dtb|linux-u-boot|armbian-|base-files$|sudo$|openssh-server$|network-manager|wpasupplicant$|iwd$|bluez|blueman$|pipewire|wireplumber|pulseaudio|lightdm|slick-greeter$|sddm|xserver-xorg|xwayland$|plasma-|libplasma|kwin|konsole$|dolphin$|nemo$|nemo-data$|nautilus$|thunar$|pcmanfm|caja$|bluedevil$|systemsettings$|powerdevil|kscreen$|kde-cli-tools|kdeconnect$|polkit|xdg-desktop-portal|cinnamon|muffin|cjs$|gnome-terminal|xfce4-terminal$|xterm$|qterminal$|chromium|flatpak$|git$|gh$|love$|btop$|htop$|python3$|python3-minimal$|perl$|rsync$|initramfs-tools|plymouth|libreoffice)'
# pakiety-zbiory: ich zniknięcie nie usuwa samego pulpitu
META='^(kde-full|kde-standard|kde-plasma-desktop|kdeedu|kdegames|kdeutils|kdesdk|kdeaccessibility|task-.*|cinnamon-desktop-environment|cinnamon-core|plasma-desktop-meta)$'

main() {
[ "$(id -u)" = 0 ] || die "Uruchom przez sudo: sudo bash usun-aplikacje.sh"
TRYB="${1:-}"; ZOSTAW=" "
case "$TRYB" in
  ""|lista) ;;
  zostaw) shift; [ $# -gt 0 ] || die "Podaj nazwy pakietów, np.: zostaw ark kate"; ZOSTAW=" $* ";;
  *) die "Użyj: sudo bash usun-aplikacje.sh [lista | zostaw pakiet...]";;
esac
chroniony() { [[ $1 =~ $CHRON ]] && ! [[ $1 =~ $META ]]; }

T=$(mktemp -d) || die "Brak miejsca na dysku."
trap 'rm -rf "$T"' EXIT
echo "▶ Przeglądam menu programów..."
for f in /usr/share/applications/*.desktop /usr/share/applications/kde4/*.desktop /usr/share/applications/kf5/*.desktop; do
  [ -f "$f" ] || continue
  awk -F= -v f="$f" '
    /^\[/ { w = ($0 == "[Desktop Entry]") }
    w && $1=="Name" { n=$2 } w && $1=="Name[pl]" { pl=$2 }
    w && $1=="Categories" { c=";" $2 ";" } w && $1=="NoDisplay" && tolower($2)=="true" { h=1 }
    w && $1=="Type" { t=$2 }
    END {
      if (h || t!="Application") exit
      # ustawienia, dostępność i terminale to nie zwykłe akcesoria
      if (c ~ /;(Settings|Accessibility|TerminalEmulator|FileManager|PackageManager);/) exit
      k=""
      if (c ~ /;Game;/) k="Gry"; else if (c ~ /;Education;/) k="Edukacja"; else if (c ~ /;Science;/) k="Nauka"
      else if (c ~ /;Development;/) k="Programowanie"; else if (c ~ /;Utility;/) k="Akcesoria"
      if (k!="") print k "\t" (pl!="" ? pl : n) "\t" f
    }' "$f"
done | sort > "$T/menu"
: > "$T/lista"
while IFS=$'\t' read -r k n f; do
  p=$(dpkg -S "$f" 2>/dev/null | head -1 | sed 's/: .*//; s/:.*//; s/,.*//')
  [ -n "$p" ] || continue
  if chroniony "$p" || [[ $ZOSTAW == *" $p "* ]]; then continue; fi
  printf '%s\t%s\t%s\n' "$k" "$n" "$p" >> "$T/lista"
done < "$T/menu"
PK=$(cut -f3 "$T/lista" | sort -u | tr '\n' ' ')
[ -n "${PK// /}" ] || { echo "✅ Nie ma już czego usuwać."; exit 0; }

# próba na sucho: co apt usunąłby razem z tymi programami?
sucho() { apt-get -s purge "$@" 2>/dev/null | awk '/^(Remv|Purg)/{print $2}' | sed 's/:.*//' | sort -u; }
zly() { local x; while read -r x; do if chroniony "$x" || [[ $ZOSTAW == *" $x "* ]]; then echo "$x"; fi; done; }
USUN=$(sucho $PK)
[ -n "$USUN" ] || die "apt zgłasza problem. Wpisz: sudo apt --fix-broken install"
if [ -n "$(echo "$USUN" | zly)" ]; then
  echo "▶ Sprawdzam każdy program osobno (to chwilę potrwa)..."
  OK=""
  for p in $PK; do
    z=$(sucho "$p" | zly | tr '\n' ' ')
    if [ -n "$z" ]; then echo "  zostaje: $p (potrzebuje go: $z)"; else OK="$OK $p"; fi
  done
  PK="$OK"; [ -n "${PK// /}" ] || die "Każdy z tych programów jest potrzebny systemowi. Nic nie usunąłem."
  USUN=$(sucho $PK)
  [ -z "$(echo "$USUN" | zly)" ] || die "Usunięcie ruszyłoby ważne pakiety: $(echo "$USUN" | zly | tr '\n' ' '). Nic nie usunąłem."
fi

echo; POP=""
while IFS=$'\t' read -r k n p; do
  [[ " $PK " == *" $p "* ]] || continue
  [ "$k" = "$POP" ] || { printf '\n── %s ──\n' "$k"; POP=$k; }
  printf '  %-34s (%s)\n' "$n" "$p"
done < "$T/lista"
DOD=$(for x in $USUN; do [[ " $PK " == *" $x "* ]] || echo -n "$x "; done)
[ -z "$DOD" ] || printf '\nRazem z nimi znikną też: %s\n' "$DOD"
[ "$TRYB" = lista ] && { printf '\nTo tylko lista, nic nie usunąłem.\n'; exit 0; }
printf '\nChcesz coś zachować? Przerwij i użyj: zostaw nazwa (nazwa jest w nawiasie).\n'
read -r -p "Wpisz USUWAM: " a; [ "$a" = USUWAM ] || die "Przerwano. Nic nie usunąłem."

# zabezpieczenie: reszta pulpitu nie może zostać uznana za zbędną przez autoremove
for m in $USUN; do [[ $m =~ $META ]] && dpkg-query -W -f='${Depends}, ${Recommends}\n' "$m"; done 2>/dev/null |
  tr ',|' '\n\n' | sed 's/(.*//; s/:any//; s/ //g' | sort -u > "$T/zal"
dpkg-query -W -f='${db:Status-Abbrev} ${Package}\n' | awk '/^[ih]i/{print $2}' | sort -u > "$T/inst"
{ comm -12 "$T/zal" "$T/inst"; while read -r p; do chroniony "$p" && [[ $p != lib* ]] && echo "$p"; done < "$T/inst"; } |
  sort -u | grep -vxF "$(echo "$USUN")" | xargs -r apt-mark manual >/dev/null

WOLNE=$(df -Pm / | awk 'NR==2{print $4}')
apt-get -y purge $PK || die "apt zgłosił błąd. Wyślij mi ten tekst."
apt-get clean
printf '\n✅ Gotowe! Odzyskane miejsce: ok. %s MB. Wyloguj się i zaloguj, żeby odświeżyć menu.\n' "$(( $(df -Pm / | awk 'NR==2{print $4}') - WOLNE ))"
}
main "$@"; exit
