# Part 4: Port Evolution, Troubleshooting & Solutions (v1.0.0 → v1.1.0)

This document chronicles every major technical hurdle encountered from the initial ARM64 iPadOS bring-up through the `v1.1.0` release, together with root-cause diagnostics and verified fixes.

---

## Phase 1: Initial iPadOS ARM64 Bring-Up (`v1.0.0`)

### 1. Guest Memory Demand-Paging Without POSIX Signal Conflicts
* **Problem:** Desktop builds rely on `SIGSEGV` handlers to commit guest virtual address pages on first access. On iPadOS, LLDB/debuggers and iOS runtime hooks intercept `SIGSEGV` before user handlers run, causing immediate crashes on boot.
* **Solution:** Replaced POSIX `SIGSEGV` paging with a dedicated Mach exception server thread (`mach_msg_server` listening for `EXC_BAD_ACCESS`), mapping guest memory pages cleanly on demand.

### 2. 256 MB Guest Stack Switching on ARM64
* **Problem:** Recompiled x86 Win32 code expects a deep, contiguous Windows stack layout that overflows the default iOS main thread stack.
* **Solution:** Implemented inline ARM64 assembly in `RunOnStack` to pivot `sp` onto a dedicated 256 MB guest stack and restore callee-saved host registers cleanly on return.

### 3. Static Library Self-Registration Stripping
* **Problem:** On iOS, HLE modules (`recomp_runtime`, `recomp_opengl`, `recomp_mss32`, `recomp_dsound`, `recomp_bink`, `recomp_d3d7`, `recomp_d3d9`, `recomp_xinput`, `recomp_dinput8`, `recomp_dbghelp`) are linked statically rather than loaded via `dlopen`. Standard linker dead-stripping removed self-registering Win32 API hooks.
* **Solution:** Wrapped all HLE static archives in CMake's `$<LINK_LIBRARY:WHOLE_ARCHIVE,...>` generator expression so every HLE entry remains registered at startup.

### 4. Dual-Campaign Split-Screen Launcher & Sandbox Paths
* **Problem:** iPadOS apps run inside a strict container without command-line arguments to choose between *Reign of Chaos* (`war3.exe`) and *The Frozen Throne* (`war3.exe -expansion`), and game data must be user-accessible via the Apple Files app.
* **Solution:** Built a native UIKit diagonal split-screen launcher (`roc.jpg` / `TfT.jpg` with CoreImage desaturation) and configured `UIFileSharingEnabled` + `LSSupportsOpeningDocumentsInPlace` so game archives live in `Documents/WarcraftIII`.

---

## Phase 2: Touch Controls, Widescreen Modes & HUD Refinement (`v1.1.0`)

### 5. Fullscreen Widescreen Resolutions (`2360x1640` & `1180x820`)
* **Problem:** Locking the back buffer to a `4:3` aspect ratio left black pillarbox bars on modern iPads, while running exclusively at full Retina `2360x1640` increased GPU fill-rate load.
* **Solution:** Exposed both native (`2360x1640`) and half-native (`1180x820`) display modes in `user32_window.cpp` and updated `MapScreenToGame43` in `ios_touch.mm` to compute the aspect ratio dynamically from `mw / mh`. The `1180x820` mode fills the entire iPad screen edge-to-edge at a locked 60 FPS.

### 6. Collapsible `I–V` Control Group Drawer & `TAB` Button
* **Problem:** Having all five control-group buttons (`I`–`V`) permanently expanded crowded the left screen edge, and shifting `BASE`/`HP` positions when toggling groups disrupted muscle memory.
* **Solution:** Anchored `BASE` and `HP` permanently at the top of the left rail (`ios_touch.mm`) with a collapsible `I–V` toggle button underneath (showing only saved groups when collapsed) and added a `TAB` subgroup switcher on the right rail.

### 7. Stuck Touch State After Control Center or Resolution Changes
* **Problem:** Pulling down iPadOS Control Center / Notification Center or switching video resolutions interrupted active touch sequences, leaving drag/pan gestures stuck until restart. Also, `SDL_EVENT_WILL_ENTER_BACKGROUND` blacked out the screen whenever Control Center was pulled down.
* **Solution:**
  * Added observers in `RefrozenHudOverlay` (`ios_touch.mm`) for `UIApplicationDidBecomeActiveNotification` and viewport size changes in `layoutSubviews` to reset `g_fingers` and active gesture flags cleanly without altering cursor coordinate state.
  * Switched background suspension in `user32_window.cpp` from `SDL_EVENT_WILL_ENTER_BACKGROUND` to `SDL_EVENT_DID_ENTER_BACKGROUND` so the live game frame remains visible behind Control Center.

---

## Phase 3: CoreAudio Crackling, Latency & Performance (`v1.1.0`)

### 8. CoreAudio Crackling & ~200 ms Audio Lag (`winmm_wave.cpp`)
* **Problem:** Unit voice lines and click feedback crackled continuously and lagged ~200 ms behind touch input. Increasing hardware CoreAudio buffer sizes or switching to pull callbacks did not resolve it.
* **Diagnostic Findings (`sound_debug.log`):** Instrumented `waveOutWrite` in `winmm_wave.cpp` and discovered that Warcraft III routes all audio through Miles Sound System (`Mss32.dll` → `winmm.dll`) using a fixed 4-buffer ring of `8832`-byte PCM chunks (`35328` bytes total = `200.3 ms` at `44100 Hz` 16-bit stereo). Upstream `winmm_wave.cpp` used `d->slack = 16 * align` (`64` bytes / `0.36 ms`), causing `Loop()` to withhold `WOM_DONE` callbacks until the entire 4-buffer ring filled up and stalled Miles' timer.
* **Solution:** Set `d->slack = 26500` (~3 blocks / `150 ms` lookahead) in `winmm_wave.cpp`. `WOM_DONE` is now dispatched immediately as playback advances, keeping free ring buffers available at all times, eliminating crackling completely, and cutting click-to-sound latency down to ~50 ms.

### 9. Compiler `-O3`, Apple Silicon P-Core Scheduling & NVMe MPQ Read-Ahead
* **Problem:** Complex late-game scenes and `.mpq` asset streaming could cause brief frame-time spikes on Efficiency cores.
* **Solution:**
  * Upgraded `recomp_add_lifted` (`war3_lifted`) in `tools/x86recomp/CMakeLists.txt` from `-O2` to `-O3` while preserving strict `${RECOMP_X87_FP_FLAGS}` IEEE-754 compliance (`x87.h`).
  * Added `pthread_set_qos_class_self_np(QOS_CLASS_USER_INTERACTIVE, 0)` in `RunGuestThread` (`process.cpp`) so guest and service threads run on Apple Silicon Performance cores.
  * Enabled `fcntl(fd, F_RDAHEAD, 1)` on read-only file opens in `kernel32_file.cpp` and removed per-open `stderr` logging to eliminate `.mpq` streaming micro-stutters.
