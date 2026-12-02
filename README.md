Warcraft III: Reign of Chaos & The Frozen Throne — iPadOS Port
A native ARM64 static recompilation port of Warcraft III (1.26a) running natively on iPad (iPadOS 15.0 through iPadOS 26) across Apple A12 Bionic and newer processors.
Verified on iPad (Apple A12 through A16 Bionic) running iPadOS 15.0 through iPadOS 26 via standalone sideloading and LiveContainer.
This repository contains only open-source port code, build scripts, patches, and documentation. You must supply your own legally obtained copy of the game data.


Core Features

1. Platform & Performance: Single arm64 IPA package for iPadOS 15.0+, targeting Game category (public.app-category.games), with Mach exception memory handling, direct ARM64 guest stack switching, and WHOLE_ARCHIVE HLE linking.
2. Graphics & Audio: OpenGL-to-SDL3 GPU translation running natively on Apple Metal with precompiled MSL shaders at 60 FPS, paired with a 44.1 kHz CoreAudio session and interactive QoS audio thread.
3. Split-Screen Launcher & Touch UI: Diagonal jagged split-screen campaign selector with CoreImage desaturation and two-tap launch, plus side UIKit HUD panels (control groups I–V, BASE, HP, IDLE, KB, ESC) and gesture mapping (1-tap left click, 0.22s hold or double-tap right click, 1-finger box select, 2-finger camera pan, 3-finger zoom).


Installation on iPad

1. Sideload Warcraft_III_TfT_Lite_v1.1.0.ipa using AltStore, SideStore, Sideloadly, or LiveContainer.
2. Open the Apple Files app, go to On My iPad, and open the Warcraft III folder.
3. Copy your game data folder (containing war3.exe and .mpq archives) into Documents/WarcraftIII.
4. Launch the app in landscape orientation, tap a campaign to highlight it, and tap again to start.


Credits & License

• Built upon the open-source reFrozen and x86recomp static recompilation runtime, SDL3, and LLVM.
• The iPadOS platform layer, UIKit overlay, patches, and build scripts are licensed under the MIT License.
