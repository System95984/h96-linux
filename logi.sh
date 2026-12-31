#!/bin/bash
# Ekran startowy: logo po lewej, prawdziwe logi systemu obok. Dla Armbiana na H96 Pro+.
#   bash logi.sh                 włącz (logo Armbiana)
#   bash logi.sh ~/obrazek.png   włącz z własnym logo (PNG)
#   bash logi.sh cofnij          wróć do zwykłego ekranu
set -u
die() { printf '\n❌ %s\n' "$*" >&2; exit 1; }
T=/usr/share/plymouth/themes/h96-logi
CONF=/boot/extlinux/extlinux.conf
STAN=/var/lib/h96-logi
[ -f "$CONF" ] || die "To nie jest Armbian na H96 (brak $CONF)."
SET=$(command -v plymouth-set-default-theme || ls /usr/sbin/plymouth-set-default-theme 2>/dev/null) || die "Brak plymouth."

if [ "${1:-}" = cofnij ]; then
  old=$(cat "$STAN/motyw" 2>/dev/null || echo armbian)
  sudo systemctl disable h96-logi.service 2>/dev/null
  [ -f "$STAN/extlinux.conf" ] && sudo cp "$STAN/extlinux.conf" "$CONF"
  sudo "$SET" "$old" && sudo update-initramfs -u || die "Nie udało się cofnąć. Wyślij mi ten tekst."
  sync; echo "✅ Cofnięte. Wpisz: sudo reboot"; exit 0
fi

LOGO="${1:-}"
if [ -z "$LOGO" ]; then
  for f in /usr/share/plymouth/themes/armbian/bgrt-fallback.png /usr/share/plymouth/themes/armbian/watermark.png; do
    [ -f "$f" ] && { LOGO="$f"; break; }
  done
fi
[ -f "$LOGO" ] || die "Nie znalazłem logo."
[ "$(head -c 4 "$LOGO" | tail -c 3)" = PNG ] || die "Logo musi być plikiem PNG."

if ! dpkg -s plymouth-label fonts-dejavu-core >/dev/null 2>&1; then
  sudo apt-get update && sudo apt-get install -y plymouth-label fonts-dejavu-core || die "Nie udało się zainstalować czcionek. Sprawdź internet."
fi

sudo mkdir -p "$T" "$STAN"
cur=$("$SET" 2>/dev/null); [ "$cur" = h96-logi ] || echo "${cur:-armbian}" | sudo tee "$STAN/motyw" >/dev/null
[ -f "$STAN/extlinux.conf" ] || sudo cp "$CONF" "$STAN/extlinux.conf"
sudo cp "$LOGO" "$T/logo.png"; sudo chmod 644 "$T/logo.png"

sudo tee "$T/h96-logi.plymouth" >/dev/null <<'P'
[Plymouth Theme]
Name=H96 logi
Description=Logo i logi obok
ModuleName=script

[script]
ImageDir=/usr/share/plymouth/themes/h96-logi
ScriptFile=/usr/share/plymouth/themes/h96-logi/h96-logi.script
P
sudo tee "$T/h96-logi.script" >/dev/null <<'P'
Window.SetBackgroundTopColor(0, 0, 0);
Window.SetBackgroundBottomColor(0, 0, 0);
w = Window.GetWidth();
h = Window.GetHeight();

box = Math.Int(w * 0.2);
img = Image("logo.png");
iw = img.GetWidth();
ih = img.GetHeight();
s = box / iw;
if (ih * s > h * 0.5) s = h * 0.5 / ih;
lw = Math.Int(iw * s);
lh = Math.Int(ih * s);
logo = Sprite(img.Scale(lw, lh));
logo.SetPosition(Math.Int(w * 0.14 - lw / 2), Math.Int((h - lh) / 2), 2);

font = "DejaVu Sans Mono 9";
if (h > 900) font = "DejaVu Sans Mono 12";
if (h > 1500) font = "DejaVu Sans Mono 22";
probe = Image.Text("Xg", 1, 1, 1, 1, font);
lineh = probe.GetHeight();
if (lineh < 8) lineh = 16;
rows = Math.Int(h * 0.94 / lineh);
left = Math.Int(w * 0.28);
top = Math.Int(h * 0.03);
count = 0;
last = "";

fun message_cb(text) {
  if (text == "" || text == global.last) return;
  global.last = text;
  image = Image.Text(text, 0.85, 0.85, 0.85, 1, global.font);
  if (global.count < global.rows) {
    global.line[global.count] = Sprite(image);
    global.line[global.count].SetPosition(global.left, global.top + global.count * global.lineh, 1);
    global.count++;
  } else {
    first = global.line[0];
    for (i = 1; i < global.rows; i++) {
      global.line[i - 1] = global.line[i];
      global.line[i - 1].SetY(global.top + (i - 1) * global.lineh);
    }
    first.SetImage(image);
    first.SetY(global.top + (global.rows - 1) * global.lineh);
    global.line[global.rows - 1] = first;
  }
}
Plymouth.SetMessageFunction(message_cb);
P

sudo tee /usr/local/sbin/h96-logi >/dev/null <<'P'
#!/bin/bash
# Przekazuje dziennik systemu na ekran startowy, dopóki jest widoczny.
plymouth --ping 2>/dev/null || exit 0
journalctl -b -f -n 40 -o short-monotonic --no-hostname 2>/dev/null | while IFS= read -r l; do
  l=${l//[^[:print:]]/ }
  plymouth display-message --text="${l:0:170}" 2>/dev/null || plymouth --ping 2>/dev/null || break
done
exit 0
P
sudo chmod 755 /usr/local/sbin/h96-logi
sudo tee /etc/systemd/system/h96-logi.service >/dev/null <<'P'
[Unit]
Description=Logi na ekranie startowym
DefaultDependencies=no
After=plymouth-start.service systemd-journald.service
Wants=plymouth-start.service
Conflicts=shutdown.target
Before=shutdown.target
ConditionKernelCommandLine=splash

[Service]
Type=simple
ExecStart=/usr/local/sbin/h96-logi
TimeoutStopSec=2

[Install]
WantedBy=sysinit.target
P

# splash musi być włączony, a wcześniejsze "plymouth.enable=0" usunięte
TMP=$(mktemp)
sed -E '/^[[:space:]]*append/I { s/ (splash(=[^ ]*)?|quiet|loglevel=[^ ]*|plymouth\.[^ ]*|systemd\.show_status=[^ ]*)//g; s/[[:space:]]*$/ splash plymouth.ignore-serial-consoles loglevel=4/ }' "$CONF" > "$TMP"
grep -qiE '^[[:space:]]*append .*root=[^ ]+ .*splash' "$TMP" && grep -qi '^[[:space:]]*fdt ' "$TMP" || die "extlinux.conf wygląda inaczej niż powinien. Nic w nim nie zmieniłem."
sudo cp "$TMP" "$CONF" || die "Nie udało się zapisać extlinux.conf."

sudo systemctl daemon-reload
sudo systemctl enable h96-logi.service || die "Nie udało się włączyć usługi."
sudo "$SET" h96-logi || die "Nie udało się ustawić motywu."
echo "▶ Przebudowuję pliki startowe (parę minut, nie wyłączaj boxa)..."
sudo update-initramfs -u || die "Nie udało się przebudować plików startowych. Nie restartuj i wyślij mi ten tekst."
sync
printf '\n✅ Gotowe. Wpisz: sudo reboot\n   Powrót: bash logi.sh cofnij\n'
