# Linux on the H96 Pro+ TV box (Amlogic S912)

Armbian with an XFCE desktop on the H96 Pro+ TV box. It boots by itself from a USB drive, and the stock Android stays untouched in the internal storage.

## What works

| Feature | Status |
|---|---|
| Booting from USB on power-up | ✅ |
| HDMI desktop at 1920x1080 | ✅ after the fix below |
| Wi-Fi (Qualcomm QCA9377) | ✅ after the fix below |
| USB, keyboard, mouse, SSH | ✅ |
| HDMI audio | ⚠️ Should be working |
| Bluetooth, Ethernet | ❔ not tested |

Tested on: H96 Pro+ labelled 3 GB RAM / 16 GB, Android 7, Armbian 26.11 (Trixie), kernel 7.3.11.

**Note:** different boards were sold under the H96 Pro+ name, so yours may behave differently. You do this at your own risk.

## What you need

- an H96 Pro+ running Android 7 with **root**
- [Termux](https://f-droid.org/packages/com.termux/) on the box
- a USB drive or microSD card, 8 GB or larger (**everything on it will be erased**)
- a USB keyboard and the original power supply
- about 1.4 GB of free space on the box

Check for root in Termux. You should see `uid=0`:

```
su -c id
```

## Installation

The scripts print their messages in Polish. When one asks you to confirm, type `TAK` (yes).

### 1. Write Armbian to the drive

In Termux on the box, with the USB drive plugged in:

```
curl -fsSL https://raw.githubusercontent.com/System95984/h96-linux/main/tv.sh -o ~/tv.sh && bash ~/tv.sh
```

The script downloads Armbian, verifies its checksum, sets the `meson-gxm-q200` DTB, writes the drive and verifies the result. It skips the internal storage that holds Android.

### 2. Add `u-boot.ext` and boot Linux

```
curl -fsSL https://raw.githubusercontent.com/System95984/h96-linux/main/start.sh -o ~/start.sh && bash ~/start.sh
```

Without `u-boot.ext` the box ignores the drive and boots Android. The first boot takes a few minutes. Then set your passwords, user and language.

If the box boots Android again, run this in Termux:

```
su -c "reboot update"
```

### 3. Fix the display

**Symptoms:** a black screen instead of the desktop, or a square-looking picture (720x576). The console on `Ctrl+Alt+F2` works.

**Cause:** the desktop picks the fake `simpledrm` card or the Composite (AV jack) output instead of HDMI.

Log in on the console or over SSH and paste:

```
sudo bash -c '
F=/boot/extlinux/extlinux.conf
cp $F $F.backup
sed -i -E "/^[[:space:]]*append/I { s/ (video|module_blacklist)=[^ ]*//g; s/\$/ module_blacklist=simpledrm video=HDMI-A-1:1920x1080@60e video=Composite-1:d/ }" $F
mkdir -p /etc/X11/xorg.conf.d
cat > /etc/X11/xorg.conf.d/10-hd.conf <<E
Section "Monitor"
  Identifier "Composite-1"
  Option "Ignore" "true"
EndSection
Section "Monitor"
  Identifier "HDMI-1"
  Option "PreferredMode" "1920x1080"
EndSection
E
sync; grep -i append $F
'
```

The `append` line must still contain `root=UUID=...`. Then run `sudo reboot`.

If the desktop is still black, delete the saved display settings and reboot:

```
rm ~/.config/xfce4/xfconf/xfce-perchannel-xml/displays.xml
```

### 4. Fix Wi-Fi

**Symptom:** there is no `wlan0`, and `sudo dmesg | grep ath10k` shows error `-84`.

**Cause:** Armbian runs the bus to the Wi-Fi chip at 100 MHz. This unit only works at 50 MHz.

You need internet access for a moment, for example USB tethering from a phone.

```
sudo bash -c '
apt-get update -qq; apt-get install -y device-tree-compiler || exit 1
D=/boot/dtb/amlogic/meson-gxm-q200.dtb; N=/soc/apb@d0000000/mmc@70000; T=/root/q200-wifi.dtb
[ -f /boot/q200-original.dtb ] || cp $D /boot/q200-original.dtb || exit 1
cp $D $T
for p in sd-uhs-sdr12 sd-uhs-sdr25 sd-uhs-sdr50 sd-uhs-sdr104; do fdtput -d $T $N $p; done
fdtput -t i $T $N max-frequency 50000000 || exit 1
cp $T $D && cmp $T $D && sync && echo "DONE: $(fdtget -t i $D $N max-frequency)"
'
```

If you see `DONE: 50000000`, run `sudo reboot` and connect with `sudo nmtui`.

### 5. Hold kernel updates

A new kernel can overwrite the Wi-Fi fix:

```
sudo apt-mark hold linux-image-current-meson64 linux-dtb-current-meson64
```

## Extra: logo and live logs at boot

A logo on the left with real system logs scrolling next to it, like a Hackintosh in verbose mode:

```
curl -fsSL https://raw.githubusercontent.com/System95984/h96-linux/main/logi.sh -o ~/logi.sh && bash ~/logi.sh
```

- custom logo: `bash ~/logi.sh ~/logo.png`
- undo: `bash ~/logi.sh cofnij`

## Files

| File | Run it in | What it does |
|---|---|---|
| `tv.sh` | Termux on the box | Downloads and writes Armbian |
| `start.sh` | Termux on the box | Adds `u-boot.ext` and boots Linux |
| `logi.sh` | Armbian | Enables the logo and log boot screen |

## Important

- **Do not run `install-aml.sh`** if you want to keep Android. That script erases it.
- Shut the box down from the menu or with `sudo poweroff`. Cutting the power can damage the system.
- To go back to Android, shut the box down, remove the USB drive and power it on again.
- pearOS and Sober (Roblox) will not work. They are x86-64 only, and the S912 is ARM.

## Cooling mod

A 5 V fan set into the top of the case, right above the heatsink, powered from the pads of the fourth USB port. It blows downwards, and the warm air leaves through the slots on the sides and bottom. The CPU idles at about 31–33°C.

## Credits

- [Armbian](https://www.armbian.com/aml-s9xx-box/) for the system
- [devmfc](https://github.com/devmfc/amlogic-bootscripts-Armbian) for documenting how Amlogic boxes boot
- [maz-1](https://github.com/maz-1/h96-pro-plus-armbian-stuff) for the H96 Pro+ Wi-Fi information

Made by [System95984](https://github.com/System95984) with help from Claude, 30–31 December 2026.
