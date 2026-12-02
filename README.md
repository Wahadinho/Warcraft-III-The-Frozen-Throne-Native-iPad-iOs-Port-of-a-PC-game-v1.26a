# Warcraft III: Reign of Chaos & The Frozen Throne (1.26a) — Native iPadOS Port

**A native ARM64 static recompilation port of Warcraft III (1.26a) running on iPadOS 15.0 through iPadOS 26 across Apple A12 Bionic and newer chips.**

---

## Special Thanks & Upstream Credits

Huge gratitude goes to **retronative** and the upstream [reFrozen]([https://github.com](https://github.com/retronative/refrozen/)) project, alongside the **x86recomp** static recompilation toolchain. Their work lifting x86 Win32 binaries (`war3.exe`, `Game.dll`, `Storm.dll`, `Mss32.dll`) into native ARM64 code and reimplementing Win32, OpenGL, and Miles Sound System on SDL3 made this iPadOS port possible.

---

1. Sideload Warcraft_III_TfT_Lite_v1.1.0.ipa using AltStore, SideStore, Sideloadly, or LiveContainer.
2. Open the Apple Files app, go to On My iPad, and open the Warcraft III folder.
3. Copy your game data folder (containing war3.exe and .mpq archives) into Documents/WarcraftIII.
4. Launch the app in landscape orientation, tap a campaign to highlight it, and tap again to start.

* **Tested Devices:** iPad (Apple A12 through A16 Bionic) on iPadOS 15.0–26 via sideloading (AltStore, SideStore, Sideloadly) and LiveContainer.
* **No Game Data Included:** This repository hosts only open-source port code, runtime patches, build scripts, launcher artwork, and docs. Supply your own legally owned copy of Warcraft III (1.26a).

---

## Core Engineering Features

* **Universal iPadOS Package (`arm64`):** Built for iPadOS 15.0+ (`TARGETED_DEVICE_FAMILY = 2`, bundle ID `://vrkutak.com.wc3`) under `public.app-category.games` for automatic iPadOS Game Mode.
* **Mach Exception Memory Paging:** Handles `EXC_BAD_ACCESS` on a background `mach_msg_server` thread to map guest memory pages on demand without POSIX signal conflicts.
* **ARM64 Guest Stack Switching:** Uses inline ARM64 assembly in `RunOnStack` to switch onto the 256 MB guest stack and restore host registers cleanly on exit.
* **Static HLE Linking:** Wraps Win32, OpenGL, DirectSound, Miles, Bink, and Direct3D libraries in `WHOLE_ARCHIVE` so all self-registering API hooks stay intact.
* **Metal Rendering & CoreAudio:** Translates OpenGL calls via SDL3 GPU to Apple Metal (precompiled MSL shaders at 60 FPS, 4:3 aspect) and runs `AVAudioSession` at 44.1 kHz with a `QOS_CLASS_USER_INTERACTIVE` audio thread.

---

## Split-Screen Launcher & Touch Controls

### Campaign Launcher
* **Jagged Diagonal Split-Screen:** Separates *Reign of Chaos* (left) and *The Frozen Throne* (right) with CoreImage desaturation. Tap once to highlight a campaign in full color, and tap again to launch.

### Touch Gestures
* **1 Quick Tap:** Left-click (select units, buildings, abilities, minimap, menus).
* **Press & Hold (`0.22s`) or Double-Tap:** Right-click (move, attack, gather gold/lumber) without deselecting workers.
* **1-Finger Drag:** Green RTS selection box.
* **2-Finger Drag:** Smooth camera pan with an auto-stop watchdog.
* **3-Finger Pinch:** Camera zoom in and out.

### Side UIKit HUD Panels
* **Left Margin:** Control groups `I`–`V` (tap recall, double-tap center, hold save), `BASE` (`Backspace`), and `HP` (`Alt` health bars).
* **Right Margin:** `IDLE` (`F8` idle worker), `KB` (iOS keyboard), and `ESC` (cancel targeting/build or close dialogs).

---

## Installation on iPad

1. Download `Warcraft_III_TfT_Lite_v1.0.0.ipa` from **Releases** (or build it with `./scripts/build_ios_ipa.sh`).
2. Sideload the IPA using **AltStore**, **SideStore**, **Sideloadly**, or **LiveContainer**.
3. Open **Files -> On My iPad -> Warcraft III** and copy your game data (`war3.exe`, `War3.mpq`, `War3x.mpq`, `War3xLocal.mpq`, `War3Patch.mpq`) into `Documents/WarcraftIII`.
4. Launch in landscape orientation, select a campaign, and tap again to play.

---

## Documentation

* [Part 1: iPadOS ARM64 Port Engineering](docs/PART1_IOS_PORT_ENGINEERING.md)
* [Part 2: Step-by-Step Build & Packaging Guide](docs/PART2_BUILD_AND_PACKAGING.md)
* [Part 3: Architecture & Touch Controls Reference](docs/PART3_ARCHITECTURE_AND_CONTROLS.md)
- [Part 4: Port Evolution, Troubleshooting & Solutions (v1.0.0 → v1.1.0)](docs/PART4_PORT_TROUBLESHOOTING.md)

---

## License

The iPadOS platform layer, UIKit launcher/HUD, patches, build scripts, and docs are licensed under the **MIT License** (`LICENSE`). Upstream `reFrozen` and `x86recomp` components remain under their original open-source licenses.
