<p align="center">
  <img src="Assets/icon-256.png" width="128" height="128" alt="Rebranche icon">
</p>

<h1 align="center">Rebranche</h1>

<p align="center"><b>Rebranche — Auto-reconnect your network shares on Mac</b><br>
<i>Rebranché</i>, pronounced <b>ruh-bran-SHAY</b></p>

<p align="center">
  <a href="https://github.com/djmapmusic/rebranche/releases/latest">Download</a> ·
  <a href="https://www.map2.net/">MAP2.NET</a> ·
  <a href="#français">Français</a> ·
  <a href="#español">Español</a>
</p>

---

Rebranche is a small, free macOS menu bar app. It finds the SMB file servers on your local network (Synology, ZimaOS, OpenWrt, Samba…), lets you pick the shares you want, and keeps them connected — after sleep, after a network change, or when a NAS reboots.

It was born in [MAP2.NET](https://www.map2.net/), an independent home lab in Saguenay, Quebec, to keep our own servers connected. No account, no ads, nothing leaves your network.

<p align="center">
  <img src="Assets/demo.gif" width="380" alt="Rebranche in action: tick two shares, connect them; the NAS goes offline and Rebranche reconnects them on its own">
</p>

## Features

- **Finds your servers** automatically (Bonjour), or add one by name or IP address.
- **Lists the shares** of each server: tick them, click **Connect**.
- **Auto-reconnect** on wake, on network change, and every 1, 5 or 15 minutes — only for shares you connected yourself. A share you eject on purpose stays ejected.
- **Nothing on your Desktop** (optional): mounted shares stay out of the Desktop and the Finder sidebar, one click away in Rebranche.
- **No more frozen Finder**: when a NAS goes away, Rebranche releases its shares and brings them back when it returns.
- **Passwords stay in the macOS Keychain.** The login prompt is Apple's own; Rebranche never sees your password.
- **Notifications** (optional) when a share disconnects or reconnects.
- **Discreet**: a menu bar icon, with an orange dot while a share is waiting to reconnect, and a full window when you open the app.
- English, French and Spanish.

## Screenshots

<p align="center">
  <img src="Assets/screenshot-main.png" width="380" alt="Main window: connected shares and the servers found on the network">
  &nbsp;
  <img src="Assets/screenshot-about.png" width="340" alt="About window">
</p>
<p align="center">
  <img src="Assets/screenshot-settings.png" width="414" alt="General settings: language, open at login, hide shares">
</p>

<sub>Screenshots and animation use demo mode: the servers and shares shown are made up.</sub>

## Requirements

- A Mac with Apple silicon (M1 or later)
- macOS 14 Sonoma or later
- An SMB file server on your local network

## Install — first launch

Rebranche is not notarized by Apple yet. On first launch, macOS shows a warning: this is expected, and you only need to do this once.

1. Download the `.dmg` file from the [latest release](https://github.com/djmapmusic/rebranche/releases/latest), open it and drag Rebranche into **Applications**.
2. Open Rebranche. macOS blocks it: click **Done**, then go to **System Settings → Privacy & Security**. Scroll down to Rebranche, click **Open Anyway** and confirm with your password or Touch ID.
3. When macOS asks for **Local Network** access, click **Allow**. Otherwise it won't find any server.

More details: [map2.net/rebranche.html](https://www.map2.net/rebranche.html#installation)

## Privacy

Rebranche collects no data and talks to no server on the Internet. It only talks to the file servers on your local network. Passwords stay in the macOS Keychain. The code is open: anyone can check.

## Build from source

Requires Xcode (for the Swift toolchain).

```bash
./test.sh     # unit tests + translation check
./build.sh    # builds and installs ~/Applications/Rebranche.app
./release.sh  # builds dist/Rebranche-<version>.zip and .dmg
```

### Project layout

- `Sources/RebrancheCore` — pure logic (host names, `smb://` URLs, `smbutil` output, mount table), covered by tests.
- `Sources/Rebranche` — the app: system access (NetFS, Bonjour, Keychain), state, SwiftUI interface, settings.
- `Tests/RebrancheCoreTests` — unit tests.
- `Tools/translations.py` — every translated string (French is the source language).
- Demo mode (made-up servers, no network access, nothing saved) for screenshots: `Rebranche.app/Contents/MacOS/Rebranche --demo`. `--demo-shots <folder>` saves the windows as PNG, `--demo-gif <folder>` records the animation frames; `Tools/DemoMedia.swift` rounds the corners and builds the GIF.
- Open `Package.swift` in Xcode to work on the project.

Logs: open Console.app and filter on `io.github.djmapmusic.rebranche`, or use **Settings → Advanced → Export log**.

## Contributing

Bug reports and ideas are welcome in [Issues](https://github.com/djmapmusic/rebranche/issues). Translations too: all strings live in `Tools/translations.py`.

## License

Free and open source under the [MIT License](LICENSE). © 2026 djmapmusic.

---

## Français

**Rebranché** est une petite application gratuite pour Mac, née dans le labo [MAP2.NET](https://www.map2.net/) au Saguenay. Elle trouve les serveurs de fichiers de ton réseau, te laisse choisir les dossiers à connecter et s'occupe du reste : après la veille, quand le Wi-Fi change ou quand un NAS redémarre, tes dossiers reviennent tout seuls. Pas de compte, pas de pub, rien qui sort de ton réseau.

**Premier lancement :** Rebranché n'est pas encore signée par Apple. Au premier lancement, macOS affiche un avertissement : c'est normal, et ça se règle une seule fois.

1. Télécharge le fichier `.dmg` de la [dernière version](https://github.com/djmapmusic/rebranche/releases/latest), ouvre-le et glisse Rebranché dans **Applications**.
2. Ouvre Rebranché. macOS la bloque : clique **Terminé**, puis va dans **Réglages Système → Confidentialité et sécurité**. Descends jusqu'à Rebranché, clique **Ouvrir quand même** et confirme avec ton mot de passe ou Touch ID.
3. Quand macOS demande l'accès au **réseau local**, clique **Autoriser**. Sinon, elle ne trouvera aucun serveur.

Plus de détails : [map2.net/rebranche.html](https://www.map2.net/rebranche.html#installation)

Il faut un Mac à puce Apple sous macOS 14 ou plus récent.

## Español

**Rebranché** es una pequeña app gratuita para Mac, nacida en el laboratorio [MAP2.NET](https://www.map2.net/). Encuentra los servidores de archivos de tu red, te deja elegir las carpetas que quieres conectar y las mantiene conectadas: después del reposo, cuando cambia la red o cuando un NAS se reinicia. Sin cuenta, sin anuncios, nada sale de tu red.

**Instalación:** descarga el archivo `.dmg` de la [última versión](https://github.com/djmapmusic/rebranche/releases/latest), arrastra la app a Aplicaciones y permite el acceso a la red local. La app aún no está notarizada por Apple: la primera vez, ve a **Ajustes del Sistema → Privacidad y seguridad** y haz clic en **Abrir igualmente**. Más detalles (en francés e inglés): [map2.net/rebranche.html](https://www.map2.net/rebranche.html#installation)

Requiere un Mac con chip Apple y macOS 14 o posterior.
