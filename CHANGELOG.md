# Changelog

## 1.3.2 — 2026-12-29

- Fixed: "Sign In…" could stay on a server after signing in (or after a restart, even with its shares reconnected). The list refreshes as soon as one of the server's shares is connected, and a server with connected shares no longer asks to sign in.
- Fixed: the "Sign in in the Finder window…" hint now goes away once the server's list works.
- Fixed: a share could come back as "Name-1" after a slow login. A reconnection that takes longer than 45 s is no longer cancelled (which left an empty folder in /Volumes); Rebranche waits for macOS's answer instead of starting a second one.
- Fixed: Time Machine backups to a NAS were counted as disconnections of the "Time Machine" share (macOS mounts it in a hidden folder during each backup). Those system mounts are now ignored.
- Fixed: the menu bar window stays attached under the menu bar when it gets smaller (folded server, "Disconnect All"). It now fits its content.
- Manual connections no longer spin forever when macOS stops answering (its connection service can get stuck, and then the Finder is stuck too): after 2 minutes, Rebranche explains and keeps waiting for macOS's answer, without starting a second connection.
- Fixed: the log said "known network: no" by mistake when the network changed.
- The log now notes when a server's share list fails (sign-in needed, unreachable, error).
- Welcome window: tip for Macs with a notch, where macOS hides menu bar icons that don't fit.

## 1.3.1 — 2026-12-27

- Welcome window on first launch (new installs only): allow the local network, pick your shares, find the menu bar icon, keyboard shortcut, open at login, and a link to the first-launch guide.
- Fixed: automatic reconnection could stop until Rebranche was restarted, when macOS announced sleep but then cancelled it (the "wake" signal never came). Rebranche now notices it and resumes by itself.
- New: a "reconnection failed" line in the History window when a share can't be reconnected while its server answers (at most once an hour per share).
- New: a lasting log (~/Library/Logs/Rebranche/rebranche.log): launches, sleep and wake, each automatic reconnection and its result. "Export Log…" now saves all of it. No passwords, IP or hardware addresses.
- Disk image: new « Aide · Help » icon that opens the step-by-step first-launch guide (www.map2.net/rebranche-aide.html), with a button that opens the right System Settings page.

## 1.3 — 2026-12-22

- Automatic updates (Sparkle): Rebranche checks once a day and offers new versions; updates are signed and a tampered file is refused.
- Wake-on-LAN: Rebranche learns each server's hardware address and can wake a sleeping NAS (menu of the server, or automatically when needed).
- Reconnect only on my networks (optional): a network is recognized by its router; also allowed when a VPN is on.
- History window (⌘Y): disconnections, automatic reconnections, unresponsive servers and wake signals, kept on this Mac (300 events).
- Health light next to each server: green (fine), orange (a share is waiting, or 3+ outages in 24 h), red (not responding), grey (not checked yet).
- Share groups: save checked (or connected) shares as a group, then connect or disconnect the whole group in one click.
- Global keyboard shortcut (default ⌃⌥⌘R) to open or close the window from any app.
- Shortcuts app actions: connect/disconnect a group, reconnect my shares, disconnect everything, open Rebranche. Also `rebranche://` links.
- Export and import settings (servers, groups, networks, preferences — never passwords).
- Nicer disk image: "drag to Applications" background with first-launch help, and the orange icon on the mounted disk.
- Fixed: after the Mac woke up, checks that piled up during sleep could all fail together and unmount shares that were fine (which could then ask for a password again).
- A single outage no longer counts as several disconnections in the health light.
- Runs on Intel Macs too (universal app: Apple silicon + Intel).
- The map2.net link in the About window opens the Rebranche page directly.
- Demo mode for screenshots (made-up servers, no network access).

## 1.2 — 2026-12-21

- New orange icon, orange accents, and an orange dot in the menu bar while a share waits to reconnect.
- Settings window: language, launch at login, hide shares, check interval (1, 5 or 15 min), what to do with a silent server, notifications, log export, reset.
- About window: version, MAP2.NET and GitHub links, issue reporting, MIT license.
- English and Spanish translations (French is the source language).
- Optional notifications when a share disconnects or reconnects.

## 1.1 — 2026-12-21

- Renamed from "Mes Partages" to Rebranche / Rebranché (settings carried over).
- Modern Bonjour discovery with real host name resolution.
- Soft mounts, 45 s timeout on automatic reconnects, and automatic unmount of shares whose server stopped responding (no more frozen Finder).
- A share mounted by name and by IP address is recognized as the same share.
- Share names with `#`, `?`, `%`, accents or spaces handled correctly.
- Logging (Console.app), version number, VoiceOver labels.
- Swift package with unit tests.

## 1.0 — 2026-12-21

- First version: menu bar app that discovers SMB servers, lists their shares, connects them, and reconnects them automatically.
