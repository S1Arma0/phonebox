# PhoneBox Legacy für iPad mini 1 (iOS 8.4.1, 32-Bit `armv7`)

Schlanker, **rein nativer Objective-C UIKit-Client** (ohne WebView / ohne JavaScript-Engine) für alte 32-Bit-iOS-Geräte wie das **iPad mini 1. Generation (A1432, Apple A5, 512 MB RAM, iOS 8.4.1 Jailbroken)**.

## Warum diese Architektur?
- **~18–28 MB RAM** statt 150+ MB WebView-Overhead (verhindert Jetsam-Abstürze auf 512 MB RAM).
- **60 FPS** auf dem Apple A5 durch direktes Frame-Layout & CoreGraphics-Charts/Gauges.
- **Unveränderter Desktop-Agent:** Spricht nativ das PhoneBox-Protokoll über **TLS 1.2 + SHA-256 Certificate Pinning** (`SecTrustGetCertificateAtIndex` + `CommonCrypto`), unterstützt **WLAN / Tailscale** sowie **USB-Kabel** (`IosUsbBridge.cs` via POSIX-Sockets + `HMAC-SHA256`).
- **Wetter ohne 2015-Root-CA-Probleme:** Ruft Open-Meteo über den Agent-eigenen `/api/proxy`-Endpunkt ab.

## Unterstützte native Widgets & Funktionen
- **Grid-Engine:** Übernimmt deine im PC-Editor konfigurierten Seiten (`12×6` / `tabletRows` im Querformat, automatisches Packing im Hochformat) und lädt Änderungen live bei `cfgVersion`-Wechsel nach.
- **Widgets:** `clock` / `analog` / `wordclock` (mit Live-Wetter & PC-Status), `stat`, `gauge`, `gpu`, `battery`, `chart` (Live-Verlaufsdiagramm, 60 Samples), `meters`, `media` / `media-remote` (mit auf 256 px herunterskaliertem Album-Cover + Play/Pause/Prev/Next/Mute), `volume`, `shortcuts` / `app-dock` (Touch-Tasten → `POST /api/run/{id}`), `quotas` / `quotaring`, `sessions`, `github`, `processes` / `topprocs`, `note`, `push`, `inbox`, `forecast`, `onair`, `command`, `pomodoro` / `timer` / `stopwatch`.
- **AI-Approval-Overlay:** Vollbild-Abfrage für Claude Code / Codex / OpenCode / Cursor / WorkBuddy (`Allow`, `Always allow` mit Countdown, `Deny`, High-Risk-Doppeltipp).
- **Nachtmodus & Kiosk:** Bildschirm bleibt im Vordergrund aktiv (`idleTimerDisabled = YES`), optionaler abgedunkelter Nachtmodus.

## Bauen über GitHub Actions (empfohlen)
1. Pushe dieses Repo (oder einen Fork mit `ios/PhoneBoxLegacy/` und `.github/workflows/ios-legacy-armv7.yml`) auf GitHub.
2. Öffne auf GitHub den Tab **Actions → Build PhoneBox Legacy (iOS 8.4.1 / armv7) → Run workflow**.
3. Lade nach ~2–3 Minuten das Artifact **`phonebox-legacy-ios8-armv7`** herunter. Es enthält:
   - `PhoneBoxLegacy-iOS8-armv7.deb` (`gzip`-komprimiert, kompatibel mit iOS 8.4.1 `dpkg`/Filza)
   - `PhoneBoxLegacy-iOS8-armv7.ipa` (`ldid`-signiert für AppSync Unified / Filza / Sideloadly)
   - `PhoneBoxLegacy-iOS8-armv7.app.zip` (direkt für `/Applications/PhoneBoxLegacy.app`)

## Optional: Lokaler Build per Docker
```bash
cd ios/PhoneBoxLegacy
docker build -t phonebox-legacy-builder .
docker run --rm -v "$PWD:/src" phonebox-legacy-builder
```
Die fertigen Pakete liegen anschließend in `ios/PhoneBoxLegacy/dist/`.

## Installation auf dem jailbroken iPad mini 1 (iOS 8.4.1)

### Methode A: `.deb` via SSH oder Filza (empfohlen — benötigt kein AppSync!)
1. Kopiere `PhoneBoxLegacy-iOS8-armv7.deb` aufs iPad (z. B. per `scp` nach `/tmp/` oder per Filza WebDAV).
2. Installiere das Paket:
   - **Per SSH:**
     ```sh
     dpkg -i /tmp/PhoneBoxLegacy-iOS8-armv7.deb
     su mobile -c uicache
     ```
   - **Per Filza:** Auf die `.deb`-Datei tippen → **Installieren** → danach ggf. Respring.
3. Das **PhoneBox**-Icon erscheint auf dem Homescreen (installiert in `/Applications/PhoneBoxLegacy.app`).

### Methode B: `.ipa` mit AppSync Unified + Filza (oder Sideloadly)
1. Stelle sicher, dass **AppSync Unified** (über Cydia) auf dem iPad installiert ist.
2. Kopiere `PhoneBoxLegacy-iOS8-armv7.ipa` aufs iPad, öffne sie in **Filza** und tippe auf **Installieren**.

### Methode C: `.app` direkt nach `/Applications` kopieren
1. Entpacke `PhoneBoxLegacy-iOS8-armv7.app.zip` nach `/Applications/PhoneBoxLegacy.app`.
2. Setze Rechte und aktualisiere den Icon-Cache per SSH:
   ```sh
   chmod 0755 /Applications/PhoneBoxLegacy.app/PhoneBoxLegacy
   chown -R root:wheel /Applications/PhoneBoxLegacy.app
   su mobile -c uicache
   ```

## Erste Einrichtung & Kopplung
1. Starte den unveränderten **PhoneBox Desktop-Agent** auf deinem PC (`http://127.0.0.1:8765`).
2. Aktiviere **Settings → General → Wi-Fi & Tailscale → Let the phone connect without the USB cable**, speichere und starte den Agent neu.
3. Klicke auf **Pair a phone over Wi-Fi** — es erscheint ein QR-Code samt 8-stelligem Prüfcode (z. B. `A1B2 C3D4`).
4. Öffne **PhoneBox** auf dem iPad, tippe auf **QR-Code mit Kamera scannen** (oder füge den Pairing-Link ein), vergleiche den Prüfcode und bestätige mit **Koppeln**.
5. **USB-Kabel (optional):** Nach der einmaligen WLAN-Kopplung kannst du das iPad einfach per Lightning-Kabel an den PC anschließen (unter Windows muss *Apple Mobile Device Support* / iTunes installiert sein). Der Agent erkennt das iPad automatisch über `usbmuxd`; oben rechts unter `•••` erscheint **USB-Kabel aktiv**.
