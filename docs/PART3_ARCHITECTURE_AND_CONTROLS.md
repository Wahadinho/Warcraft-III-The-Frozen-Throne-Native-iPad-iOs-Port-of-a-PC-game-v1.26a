# Part 3: Architecture & Touch Controls

## 1. Split-Screen Campaign Launcher
UIKit split-screen view with a diagonal jagged divider, CoreImage desaturation on unselected artwork, and two-tap launch (classic vs expansion mode).

## 2. Touch Gestures
- 1 Quick Tap: Left-click (select units, buildings, abilities, menus)
- Hold (0.22s) or Double-Tap: Right-click (move, attack, gather gold/lumber)
- 1-Finger Drag: Selection box
- 2-Finger Drag: Smooth camera pan with auto-stop watchdog
- 3-Finger Pinch: Camera zoom

## 3. Side UIKit HUD Panels
- Left margin: Control groups I-V (tap recall, double-tap center, hold save), BASE (Backspace), HP (Alt toggle)
- Right margin: IDLE worker (F8), KB (iOS keyboard), ESC (Cancel/Close)
