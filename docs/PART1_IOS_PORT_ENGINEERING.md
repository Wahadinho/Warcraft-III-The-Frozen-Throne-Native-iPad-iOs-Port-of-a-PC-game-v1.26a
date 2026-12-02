# Part 1: iPadOS ARM64 Port Engineering

## 1. Demand-Paged Guest Memory via Mach Exceptions
On iPadOS, POSIX signal handlers conflict with system debuggers and process management. The runtime registers a native Mach exception port (EXC_BAD_ACCESS) serviced by a background thread running mach_msg_server, inspecting __far and __esr to map guest pages on demand.

## 2. Direct ARM64 Guest Stack Switching
Apple disabled getcontext/swapcontext on iOS (ENOSYS). RunOnStack uses inline ARM64 assembly to preserve x19/sp, switch to the 256 MB guest stack, branch-and-link into the guest entry trampoline, and restore sp on exit.

## 3. Whole-Archive Static Linking
All HLE static targets (Win32, OpenGL, DirectSound, Miles) are linked with WHOLE_ARCHIVE so self-registering API hook tables are preserved in the single iOS executable.

## 4. OpenGL to Apple Metal & CoreAudio
OpenGL calls translate to SDL3 GPU (Apple Metal, precompiled MSL shaders, 60 Hz). AVAudioSession runs at 44100 Hz with a 15 ms I/O buffer and a QOS_CLASS_USER_INTERACTIVE audio thread.
