# Part 2: Step-by-Step Build & Packaging Guide

## 1. Prerequisites
- macOS with Xcode 15+ and Command Line Tools installed
- Homebrew packages: cmake, ninja, llvm

```bash
xcode-select --install
brew install cmake ninja llvm
```

## 2. Clone Upstream & Apply iPadOS Patch
Clone the upstream runtime submodule and apply the iOS/iPadOS ARM64 patch:

```bash
git submodule update --init --recursive
git -C tools/x86recomp apply ../../patches/x86recomp-ios.patch
```

## 3. Build iOS arm64 Dependencies (SDL3)
Cross-compile SDL3 as a static arm64 library for iOS 15.0+:

```bash
cmake -S third_party/SDL -B third_party/ios/build-sdl \
  -DCMAKE_SYSTEM_NAME=iOS \
  -DCMAKE_OSX_ARCHITECTURES=arm64 \
  -DCMAKE_OSX_DEPLOYMENT_TARGET=15.0 \
  -DBUILD_SHARED_LIBS=OFF \
  -DCMAKE_INSTALL_PREFIX="$PWD/third_party/ios/install"
cmake --build third_party/ios/build-sdl --config Release --target install -j$(sysctl -n hw.ncpu)
```

## 4. Build & Package Warcraft_III_TfT_Lite_v1.0.0.ipa
Run the automated packaging script from the repository root:

```bash
chmod +x scripts/build_ios_ipa.sh
./scripts/build_ios_ipa.sh
```

The output package is generated at:

```text
build/ios/Warcraft_III_TfT_Lite_v1.0.0.ipa
```

## 5. Manual CMake & Xcode Build (Alternative)
If you prefer running CMake and xcodebuild directly:

```bash
cmake -S . -B build/ios -G Xcode \
  -DCMAKE_SYSTEM_NAME=iOS \
  -DCMAKE_OSX_ARCHITECTURES=arm64 \
  -DCMAKE_OSX_DEPLOYMENT_TARGET=15.0 \
  -DCMAKE_FIND_ROOT_PATH_MODE_PACKAGE=BOTH \
  -DCMAKE_FIND_ROOT_PATH_MODE_INCLUDE=BOTH \
  -DCMAKE_FIND_ROOT_PATH_MODE_LIBRARY=BOTH \
  -DCMAKE_PREFIX_PATH="\$PWD/third_party/ios/install" \
  -DRECOMP_LLVM_ROOT="\$PWD/third_party/ios/install"

xcodebuild -project build/ios/reFrozen.xcodeproj \
  -scheme refrozen -configuration Release \
  -sdk iphoneos -arch arm64 \
  CODE_SIGN_IDENTITY="" CODE_SIGNING_REQUIRED=NO CODE_SIGNING_ALLOWED=NO build
```
