#!/bin/bash
# Własny ekran logowania "kapi" dla SDDM: profilowe, nazwa i hasło na środku, wybór pulpitu w rogu.
#   sudo bash logowanie.sh               zainstaluj
#   sudo bash logowanie.sh tapeta.png    zainstaluj z własnym tłem
#   sudo bash logowanie.sh cofnij        wróć do wyglądu KDE (Breeze)
set -u
die() { printf '\n❌ %s\n' "$*" >&2; exit 1; }
[ "$(id -u)" = 0 ] || die "Uruchom przez sudo: sudo bash logowanie.sh"
M=/usr/share/sddm/themes/kapi
C=/etc/sddm.conf.d/zz-kapi.conf
if [ "${1:-}" = cofnij ]; then
  rm -f "$C"; rm -rf /usr/share/sddm/themes/kapi
  echo "✅ Usunięto motyw. Po restarcie wróci poprzedni ekran SDDM."; exit 0
fi
TLO="${1:-}"
[ -z "$TLO" ] || [ -f "$TLO" ] || die "Nie ma takiego obrazka: $TLO"
U="${SUDO_USER:-}"; [ -n "$U" ] && [ "$U" != root ] || U=$(getent passwd 1000 | cut -d: -f1)
[ -n "$U" ] || die "Nie znalazłem użytkownika."
H=$(getent passwd "$U" | cut -d: -f6)

if [ ! -x /usr/bin/sddm ] || [ ! -x /usr/bin/sddm-greeter-qt6 ] || ! dpkg -s qml6-module-qtquick >/dev/null 2>&1; then
  echo "▶ Doinstalowuję SDDM..."
  apt-get update; DEBIAN_FRONTEND=noninteractive apt-get install -y sddm qml6-module-qtquick || die "Nie udało się zainstalować SDDM."
fi
[ -x /usr/bin/sddm-greeter-qt6 ] || die "Ten SDDM nie ma wersji Qt6. Nic nie zmieniłem."

mkdir -p "$M/avatars" || die "Brak dostępu."
cat > "$M/metadata.desktop" <<'E'
[SddmGreeterTheme]
Name=Kapi
Description=Prosty ekran logowania
Author=System95984
License=MIT
Type=sddm-theme
Version=1.0
MainScript=Main.qml
ConfigFile=theme.conf
Theme-Id=kapi
Theme-API=2.0
QtVersion=6
E
rm -f "$M"/tlo.*
B=""
if [ -n "$TLO" ]; then B="tlo.${TLO##*.}"; install -m 644 "$TLO" "$M/$B"; fi
printf '[General]\nbackground=%s\n' "$B" > "$M/theme.conf"
for f in "/var/lib/AccountsService/icons/$U" "$H/.face.icon" "$H/.face"; do
  [ -s "$f" ] && { install -m 644 "$f" "$M/avatars/$U"; break; }
done

cat > "$M/Main.qml" <<'E'
import QtQuick

Rectangle {
    id: root
    width: 1920; height: 1080
    color: "#14161c"
    property real u: height / 1080
    property int userIndex: Math.max(0, userModel.lastIndex)
    property int sessionIndex: Math.max(0, sessionModel.lastIndex)
    property string login: ""
    property string nazwa: ""
    property string ikona: ""
    property string sesja: ""
    property bool czeka: false

    function zaloguj() {
        if (czeka) return
        czeka = true
        komunikat.text = "Logowanie..."
        sddm.login(login, haslo.text, sessionIndex)
    }

    // odczyt użytkowników i pulpitów z SDDM
    Repeater {
        id: users
        model: userModel
        Item {
            property bool wybrany: index === root.userIndex
            function ustaw() {
                if (!wybrany) return
                root.login = model.name
                root.nazwa = model.realName ? model.realName : model.name
                root.ikona = model.icon ? model.icon : ""
            }
            onWybranyChanged: ustaw()
            Component.onCompleted: ustaw()
        }
    }
    Repeater {
        id: sesje
        model: sessionModel
        Item {
            property bool wybrany: index === root.sessionIndex
            function ustaw() { if (wybrany) root.sesja = model.name }
            onWybranyChanged: ustaw()
            Component.onCompleted: ustaw()
        }
    }

    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0; color: "#232a3d" }
            GradientStop { position: 1; color: "#101218" }
        }
    }
    Image {
        id: tlo
        anchors.fill: parent
        source: config.background ? config.background : ""
        fillMode: Image.PreserveAspectCrop
        sourceSize.width: root.width
    }
    Rectangle { anchors.fill: parent; color: "#000000"; opacity: 0.45; visible: tlo.status === Image.Ready }
    MouseArea { anchors.fill: parent; onClicked: { lista.visible = false; haslo.forceActiveFocus() } }

    Column {
        anchors.centerIn: parent
        spacing: 22 * root.u

        Item {
            width: 190 * root.u; height: width
            anchors.horizontalCenter: parent.horizontalCenter
            Rectangle {
                anchors.fill: parent; radius: width / 2; color: "#3d4a6b"
                Text {
                    anchors.centerIn: parent; color: "white"
                    text: root.nazwa.charAt(0).toUpperCase()
                    font.pixelSize: 88 * root.u
                }
            }
            Image {
                id: wlasny; visible: false; asynchronous: false
                source: root.login ? Qt.resolvedUrl("avatars/" + root.login) : ""
                onStatusChanged: kolo.requestPaint()
            }
            Image {
                id: zmodelu; visible: false; asynchronous: false
                source: root.ikona
                onStatusChanged: kolo.requestPaint()
            }
            Canvas {
                id: kolo
                anchors.fill: parent
                onPaint: {
                    var c = getContext("2d")
                    c.reset()
                    var o = wlasny.status === Image.Ready ? wlasny : zmodelu.status === Image.Ready ? zmodelu : null
                    if (!o) return
                    var b = Math.min(o.implicitWidth, o.implicitHeight)
                    c.beginPath(); c.arc(width / 2, height / 2, width / 2, 0, 2 * Math.PI); c.clip()
                    c.drawImage(o, (o.implicitWidth - b) / 2, (o.implicitHeight - b) / 2, b, b, 0, 0, width, height)
                }
            }
            MouseArea {
                anchors.fill: parent
                enabled: users.count > 1
                onClicked: { root.userIndex = (root.userIndex + 1) % users.count; haslo.text = ""; haslo.forceActiveFocus() }
            }
        }

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: root.nazwa; color: "white"
            font.pixelSize: 38 * root.u; font.weight: Font.Medium
        }

        Rectangle {
            id: pole
            width: 380 * root.u; height: 58 * root.u; radius: height / 2
            anchors.horizontalCenter: parent.horizontalCenter
            color: "#33ffffff"
            border.width: Math.max(1, 2 * root.u)
            border.color: haslo.activeFocus ? "#9db7ff" : "#55ffffff"
            TextInput {
                id: haslo
                anchors.fill: parent
                anchors.leftMargin: 26 * root.u; anchors.rightMargin: 26 * root.u
                verticalAlignment: TextInput.AlignVCenter
                horizontalAlignment: TextInput.AlignHCenter
                echoMode: TextInput.Password
                color: "white"; clip: true; focus: true
                font.pixelSize: 24 * root.u
                onAccepted: root.zaloguj()
                Keys.onPressed: function(e) {
                    if (e.key === Qt.Key_F1 && sesje.count > 0) { root.sessionIndex = (root.sessionIndex + 1) % sesje.count; e.accepted = true }
                    else if (e.key === Qt.Key_Escape) { lista.visible = false; haslo.text = ""; e.accepted = true }
                }
            }
            Text {
                anchors.centerIn: parent; text: "Password"
                visible: haslo.text === ""; color: "#b8c0d4"
                font.pixelSize: 22 * root.u
            }
        }

        Text {
            id: komunikat
            anchors.horizontalCenter: parent.horizontalCenter
            height: 30 * root.u
            color: "#ffb4a8"; font.pixelSize: 20 * root.u
            text: ""
        }
    }
    Text {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom; anchors.bottomMargin: 130 * root.u
        visible: keyboard.capsLock
        text: "Caps Lock jest włączony"; color: "#ffd98a"; font.pixelSize: 20 * root.u
    }

    // lewy dolny róg: wybór pulpitu
    Rectangle {
        id: przycisk
        anchors.left: parent.left; anchors.bottom: parent.bottom; anchors.margins: 36 * root.u
        width: napis.implicitWidth + 44 * root.u; height: 50 * root.u; radius: height / 2
        color: mysz.containsMouse ? "#44ffffff" : "#26ffffff"
        Text { id: napis; anchors.centerIn: parent; text: root.sesja + "  ▴"; color: "white"; font.pixelSize: 20 * root.u }
        MouseArea { id: mysz; anchors.fill: parent; hoverEnabled: true; onClicked: lista.visible = !lista.visible }
    }
    Rectangle {
        id: lista
        visible: false
        anchors.left: przycisk.left; anchors.bottom: przycisk.top; anchors.bottomMargin: 12 * root.u
        width: 420 * root.u; height: kol.height + 20 * root.u; radius: 16 * root.u
        color: "#f0222836"
        Column {
            id: kol
            x: 10 * root.u; y: 10 * root.u; width: parent.width - 20 * root.u
            Repeater {
                model: sessionModel
                Rectangle {
                    width: kol.width; height: 48 * root.u; radius: 10 * root.u
                    color: index === root.sessionIndex ? "#5570c0" : mm.containsMouse ? "#33ffffff" : "transparent"
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        x: 16 * root.u; width: parent.width - 32 * root.u; elide: Text.ElideRight
                        text: model.name; color: "white"; font.pixelSize: 20 * root.u
                    }
                    MouseArea {
                        id: mm; anchors.fill: parent; hoverEnabled: true
                        onClicked: { root.sessionIndex = index; lista.visible = false; haslo.forceActiveFocus() }
                    }
                }
            }
        }
    }

    // prawy dolny róg: zasilanie
    Row {
        anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.margins: 36 * root.u
        spacing: 14 * root.u
        Repeater {
            model: ["Restart", "Wyłącz"]
            Rectangle {
                width: t.implicitWidth + 44 * root.u; height: 50 * root.u; radius: height / 2
                color: m.containsMouse ? "#44ffffff" : "#26ffffff"
                Text { id: t; anchors.centerIn: parent; text: modelData; color: "white"; font.pixelSize: 20 * root.u }
                MouseArea { id: m; anchors.fill: parent; hoverEnabled: true; onClicked: index === 0 ? sddm.reboot() : sddm.powerOff() }
            }
        }
    }

    Connections {
        target: sddm
        function onLoginFailed() { root.czeka = false; haslo.text = ""; komunikat.text = "Złe hasło, spróbuj jeszcze raz"; haslo.forceActiveFocus() }
        function onLoginSucceeded() { komunikat.text = "" }
    }
    Component.onCompleted: haslo.forceActiveFocus()
}
E
chmod -R a+rX "$M"

mkdir -p /etc/sddm.conf.d
printf '[Theme]\nCurrent=kapi\n' > "$C"
# /etc/sddm.conf ma pierwszeństwo, więc tam motyw nie może być wpisany na sztywno
[ -f /etc/sddm.conf ] && grep -q '^Current=' /etc/sddm.conf && sed -i.kopia 's/^Current=/#Current=/' /etc/sddm.conf

# domyślny pulpit: Cinnamon na Waylandzie (potem SDDM pamięta ostatni wybór)
W=/usr/share/wayland-sessions/cinnamon-wayland.desktop
if [ -f "$W" ]; then
  mkdir -p /var/lib/sddm
  printf '[Last]\nSession=%s\nUser=%s\n' "$W" "$U" > /var/lib/sddm/state.conf
  chown sddm:sddm /var/lib/sddm /var/lib/sddm/state.conf 2>/dev/null
else
  echo "Uwaga: nie znalazłem sesji Cinnamon (Wayland). Wybierz pulpit w rogu ekranu."
fi

# SDDM jako ekran logowania
echo /usr/bin/sddm > /etc/X11/default-display-manager
[ -f /usr/lib/systemd/system/sddm.service ] || die "Brakuje usługi SDDM. Nie restartuj i wyślij mi ten tekst."
ln -sfn /usr/lib/systemd/system/sddm.service /etc/systemd/system/display-manager.service
systemctl daemon-reload; systemctl set-default graphical.target >/dev/null 2>&1
sync
printf '\n✅ Ekran logowania gotowy. Wpisz: sudo reboot\n   Pulpit zmienisz w lewym dolnym rogu albo klawiszem F1.\n   Powrót: sudo bash logowanie.sh cofnij\n'
