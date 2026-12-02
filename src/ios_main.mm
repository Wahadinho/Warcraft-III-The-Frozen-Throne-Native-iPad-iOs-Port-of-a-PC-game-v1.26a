#import <UIKit/UIKit.h>
#import <CoreImage/CoreImage.h>
#import <AVFoundation/AVFoundation.h>
#import <SDL3/SDL.h>
#import <SDL3/SDL_main.h>
#include <cstdio>
#include <cstdlib>
#include <filesystem>
#include <string>
#include "runtime/runtime.h"

namespace {

constexpr const char* kGuestDir = "C:\\Program Files\\Warcraft III";
constexpr const char* kWar3Key = "Software\\Blizzard Entertainment\\Warcraft III";

recomp::GameConfig Config() {
  recomp::GameConfig g;
  g.id = "refrozen";
  g.guest_dir = kGuestDir;
  g.exe_name = "war3.exe";
  const std::string dir = std::string(kGuestDir) + "\\";
  for (const char* root : {"HKLM\\", "HKCU\\"}) {
    g.registry.push_back({std::string(root) + kWar3Key, "InstallPath", dir});
    g.registry.push_back({std::string(root) + kWar3Key, "GamePath", dir + "Frozen Throne.exe"});
  }
  g.registry.push_back({std::string("HKCU\\") + kWar3Key, "Program", dir + "Warcraft III.exe"});
  g.registry_dwords.push_back({std::string("HKCU\\") + kWar3Key + "\\Misc", "seenintromovie", 1});
  g.registry_dwords.push_back({std::string("HKCU\\") + kWar3Key, "Gfx OpenGL", 1});
  g.registry_dwords.push_back({std::string("HKCU\\") + kWar3Key + "\\Video", "maxfps", 120});
  g.registry_dwords.push_back({std::string("HKCU\\") + kWar3Key + "\\Video", "refreshrate", 60});
  g.registry_dwords.push_back({std::string("HKCU\\") + kWar3Key + "\\Video", "lockfb", 0});
  g.lifted_dlls = {
      {"msvcr80.dll"}, {"Storm.dll"}, {"Mss32.dll"}, {"ijl15.dll"}, {"game.dll"},
      {"redist\\miles\\Mp3dec.asi"}, {"redist\\miles\\Mssfast.m3d"},
      {"redist\\miles\\Msseax2.m3d"}, {"redist\\miles\\Mssdolby.m3d"}, {"redist\\miles\\Reverb3.flt"},
  };
  return g;
}

std::string FindGameDir() {
  NSString *docsDir = [NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES) firstObject];
  std::filesystem::path docs([docsDir UTF8String]);
  std::error_code ec;
  std::filesystem::create_directories(docs / "WarcraftIII", ec);

  std::filesystem::path candidates[] = {
    docs / "WarcraftIII", docs, docs / "WarcraftIII" / "WarcraftIII", docs / "Warcraft III"
  };
  for (const auto& c : candidates) {
    if (std::filesystem::is_regular_file(c / "war3.exe", ec)) return c.string();
  }
  for (const auto& entry : std::filesystem::recursive_directory_iterator(docs, ec)) {
    if (entry.is_regular_file(ec) && entry.path().filename() == "war3.exe") {
      return entry.path().parent_path().string();
    }
  }
  return (docs / "WarcraftIII").string();
}

UIImage* MakeDesaturatedImage(UIImage* src) {
  if (!src) return nil;
  CIImage *ci = [[CIImage alloc] initWithImage:src];
  CIFilter *f = [CIFilter filterWithName:@"CIColorControls"];
  [f setValue:ci forKey:kCIInputImageKey];
  [f setValue:@0.0 forKey:kCIInputSaturationKey];
  [f setValue:@(-0.04) forKey:kCIInputBrightnessKey];
  [f setValue:@0.92 forKey:kCIInputContrastKey];
  CIContext *ctx = [CIContext contextWithOptions:nil];
  CGImageRef cg = [ctx createCGImage:f.outputImage fromRect:ci.extent];
  UIImage *out = [UIImage imageWithCGImage:cg];
  CGImageRelease(cg);
  return out;
}

}  // namespace

@interface RefrozenLauncherView : UIView
@property (nonatomic, copy) void (^onSelectMode)(BOOL isClassic);
@property (nonatomic, assign) NSInteger selectedSide; // 0 = nijedna, 1 = RoC, 2 = TFT
@property (nonatomic, strong) UIImageView *rocView;
@property (nonatomic, strong) UIImageView *tftView;
@property (nonatomic, strong) UIImage *rocColor;
@property (nonatomic, strong) UIImage *rocGray;
@property (nonatomic, strong) UIImage *tftColor;
@property (nonatomic, strong) UIImage *tftGray;
@property (nonatomic, strong) CAShapeLayer *slashGlow;
@property (nonatomic, strong) UILabel *hintLabel;
@property (nonatomic, copy) NSString *defaultStatus;
@end

@implementation RefrozenLauncherView

// Pravi reckavi dijagonalni rez od gore-desno ka dole-levo (kao ruka preko ekrana)
- (NSArray<NSValue *> *)slashPointsForSize:(CGSize)sz {
  CGFloat w = sz.width, h = sz.height;
  CGFloat topX = w * 0.56f;
  CGFloat botX = w * 0.44f;
  const int steps = 18;
  const CGFloat jags[18] = {
    0, -7, 5, -9, 6, -4, 8, -8, 4, -6, 9, -5, 7, -8, 5, -6, 4, 0
  };
  NSMutableArray<NSValue *> *pts = [NSMutableArray arrayWithCapacity:steps + 1];
  for (int i = 0; i <= steps; i++) {
    CGFloat t = (CGFloat)i / (CGFloat)steps;
    CGFloat baseX = topX + (botX - topX) * t + (i < steps ? jags[i] : 0);
    CGFloat baseY = h * t;
    [pts addObject:[NSValue valueWithCGPoint:CGPointMake(baseX, baseY)]];
  }
  return pts;
}

- (void)applyJaggedMasks {
  CGSize sz = self.bounds.size;
  if (sz.width <= 0 || sz.height <= 0) return;
  NSArray<NSValue *> *pts = [self slashPointsForSize:sz];

  CGFloat rxOff = sz.width * 0.42f;
  self.rocView.frame = CGRectMake(-28, 44, sz.width * 0.62f, sz.height - 36);
  self.tftView.frame = CGRectMake(rxOff, 0, sz.width * 0.58f, sz.height);

  // Leva maska (Reign of Chaos - pomerena za offset rocView-a)
  UIBezierPath *leftPath = [UIBezierPath bezierPath];
  [leftPath moveToPoint:CGPointMake(28, -44)];
  for (NSValue *v in pts) {
    CGPoint p = [v CGPointValue];
    [leftPath addLineToPoint:CGPointMake(p.x + 28, p.y - 44)];
  }
  [leftPath addLineToPoint:CGPointMake(28, sz.height - 44)];
  [leftPath closePath];
  CAShapeLayer *leftMask = [CAShapeLayer layer];
  leftMask.path = leftPath.CGPath;
  self.rocView.layer.mask = leftMask;

  // Desna maska (The Frozen Throne - koordinate pomerene za rxOff)
  UIBezierPath *rightPath = [UIBezierPath bezierPath];
  [rightPath moveToPoint:CGPointMake(self.tftView.bounds.size.width, 0)];
  for (NSValue *v in pts) {
    CGPoint p = [v CGPointValue];
    [rightPath addLineToPoint:CGPointMake(p.x - rxOff, p.y)];
  }
  [rightPath addLineToPoint:CGPointMake(self.tftView.bounds.size.width, sz.height)];
  [rightPath closePath];
  CAShapeLayer *rightMask = [CAShapeLayer layer];
  rightMask.path = rightPath.CGPath;
  self.tftView.layer.mask = rightMask;

  // Reckava linija reza
  UIBezierPath *slashLine = [UIBezierPath bezierPath];
  for (NSUInteger i = 0; i < pts.count; i++) {
    CGPoint p = [pts[i] CGPointValue];
    if (i == 0) [slashLine moveToPoint:p];
    else [slashLine addLineToPoint:p];
  }
  self.slashGlow.path = slashLine.CGPath;
}

- (instancetype)initWithFrame:(CGRect)frame statusText:(NSString *)status {
  if (self = [super initWithFrame:frame]) {
    self.backgroundColor = [UIColor blackColor];
    self.selectedSide = 0;
    self.defaultStatus = status;

    NSString *resDir = [[NSBundle mainBundle] resourcePath];
    self.rocColor = [UIImage imageWithContentsOfFile:[resDir stringByAppendingPathComponent:@"roc.jpg"]];
    self.tftColor = [UIImage imageWithContentsOfFile:[resDir stringByAppendingPathComponent:@"TfT.jpg"]];
    self.rocGray = MakeDesaturatedImage(self.rocColor);
    self.tftGray = MakeDesaturatedImage(self.tftColor);

    CGFloat w = frame.size.width, h = frame.size.height;
    self.rocView = [[UIImageView alloc] initWithFrame:CGRectMake(-28, 44, w * 0.62f, h - 36)];
    self.rocView.contentMode = UIViewContentModeScaleAspectFill;
    self.rocView.clipsToBounds = YES;
    self.rocView.layer.contentsRect = CGRectMake(0.10, 0.0, 0.85, 1.0);
    self.rocView.image = self.rocGray ?: self.rocColor;
    [self addSubview:self.rocView];

    self.tftView = [[UIImageView alloc] initWithFrame:CGRectMake(w * 0.42f, 0, w * 0.58f, h)];
    self.tftView.contentMode = UIViewContentModeScaleAspectFill;
    self.tftView.clipsToBounds = YES;
    // Arthas pomeren mrvicu ulevo da se vidi cela polovina nosa uz desnu ivicu
    self.tftView.layer.contentsRect = CGRectMake(0.08, 0.02, 0.72, 0.98);
    self.tftView.image = self.tftGray ?: self.tftColor;
    [self addSubview:self.tftView];

    self.slashGlow = [CAShapeLayer layer];
    self.slashGlow.fillColor = [UIColor clearColor].CGColor;
    self.slashGlow.strokeColor = [UIColor colorWithRed:0.85 green:0.72 blue:0.35 alpha:0.95].CGColor;
    self.slashGlow.lineWidth = 3.5;
    self.slashGlow.shadowColor = [UIColor blackColor].CGColor;
    self.slashGlow.shadowRadius = 6.0;
    self.slashGlow.shadowOpacity = 0.9;
    self.slashGlow.shadowOffset = CGSizeZero;
    [self.layer addSublayer:self.slashGlow];

    // Donja traka sa uputstvom / statusom
    UIView *footer = [[UIView alloc] initWithFrame:CGRectMake(0, frame.size.height - 56, frame.size.width, 56)];
    footer.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleTopMargin;
    footer.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.72];
    [self addSubview:footer];

    self.hintLabel = [[UILabel alloc] initWithFrame:CGRectMake(20, 6, frame.size.width - 40, 44)];
    self.hintLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    self.hintLabel.textAlignment = NSTextAlignmentCenter;
    self.hintLabel.numberOfLines = 2;
    self.hintLabel.font = [UIFont systemFontOfSize:14.5 weight:UIFontWeightSemibold];
    self.hintLabel.textColor = [UIColor colorWithRed:0.98 green:0.85 blue:0.40 alpha:1.0];
    self.hintLabel.text = [NSString stringWithFormat:@"Tap a campaign to select, tap again to play  |  %@", status];
    [footer addSubview:self.hintLabel];

    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(handleTap:)];
    [self addGestureRecognizer:tap];
    [self applyJaggedMasks];
  }
  return self;
}

- (void)layoutSubviews {
  [super layoutSubviews];
  [self applyJaggedMasks];
}

- (void)handleTap:(UITapGestureRecognizer *)gr {
  CGPoint pt = [gr locationInView:self];
  CGSize sz = self.bounds.size;
  // Izracunaj X poziciju dijagonale na visini dodira pt.y
  CGFloat t = pt.y / MAX(1.0f, sz.height);
  CGFloat slashX = sz.width * (0.56f + (0.44f - 0.56f) * t);
  NSInteger tappedSide = (pt.x < slashX) ? 1 : 2; // 1 = RoC, 2 = TFT

  if (self.selectedSide == tappedSide) {
    // Drugi klik na vec selektovanu kampanju -> pokreni igru!
    if (self.onSelectMode) self.onSelectMode(tappedSide == 1);
    return;
  }

  // Prvi klik -> selektuj kampanju i oboji je u pun kolor!
  self.selectedSide = tappedSide;
  [UIView transitionWithView:self duration:0.22 options:UIViewAnimationOptionTransitionCrossDissolve animations:^{
    self.rocView.image = (tappedSide == 1) ? self.rocColor : (self.rocGray ?: self.rocColor);
    self.tftView.image = (tappedSide == 2) ? self.tftColor : (self.tftGray ?: self.tftColor);
  } completion:nil];

  self.slashGlow.strokeColor = (tappedSide == 1)
      ? [UIColor colorWithRed:1.0 green:0.78 blue:0.22 alpha:1.0].CGColor
      : [UIColor colorWithRed:0.35 green:0.82 blue:1.0 alpha:1.0].CGColor;
  self.hintLabel.text = (tappedSide == 1)
      ? @"REIGN OF CHAOS selected — Tap again to launch!"
      : @"THE FROZEN THRONE selected — Tap again to launch!";
}

@end

int main(int argc, char** argv) {
  (void)argc; (void)argv;
  NSString *docsDir = [NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES) firstObject];
  NSString *logPath = [docsDir stringByAppendingPathComponent:@"refrozen.log"];
  freopen([logPath UTF8String], "w", stdout);
  freopen([logPath UTF8String], "a", stderr);
  setvbuf(stdout, nullptr, _IONBF, 0);
  setvbuf(stderr, nullptr, _IONBF, 0);

  std::string game_dir = FindGameDir();
  std::filesystem::path exe = std::filesystem::path(game_dir) / "war3.exe";
  bool found = std::filesystem::is_regular_file(exe);

  NSString *status = found
      ? @"Game files ready"
      : @"Missing war3.exe in Files -> On My iPad -> Warcraft III -> WarcraftIII";

  SDL_SetHint(SDL_HINT_ORIENTATIONS, "LandscapeLeft LandscapeRight");
  AVAudioSession *session = [AVAudioSession sharedInstance];
  [session setCategory:AVAudioSessionCategoryPlayback error:nil];
  [session setPreferredSampleRate:44100.0 error:nil];
  [session setPreferredIOBufferDuration:0.015 error:nil];
  [session setActive:YES error:nil];
  SDL_SetHint(SDL_HINT_AUDIO_DEVICE_SAMPLE_FRAMES, "1024");
  SDL_Init(SDL_INIT_VIDEO);
  SDL_Window *launchWin = SDL_CreateWindow("reFrozen", 1024, 768, SDL_WINDOW_FULLSCREEN);
  UIWindow *uiWin = nil;
  for (UIScene *sc in [UIApplication sharedApplication].connectedScenes) {
    if ([sc isKindOfClass:[UIWindowScene class]]) {
      for (UIWindow *w in ((UIWindowScene *)sc).windows) if (w.isKeyWindow) { uiWin = w; break; }
    }
  }
  __block int chosen = -1;
  if (uiWin) {
    RefrozenLauncherView *lv = [[RefrozenLauncherView alloc] initWithFrame:uiWin.bounds statusText:status];
    lv.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    lv.onSelectMode = ^(BOOL isClassic) { chosen = isClassic ? 1 : 0; };
    [uiWin addSubview:lv];
    while (chosen < 0) {
      SDL_Event e; while (SDL_PollEvent(&e)) {}
      [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.016]];
    }
    [lv removeFromSuperview];
  } else { chosen = 0; }
  SDL_DestroyWindow(launchWin);
  SDL_QuitSubSystem(SDL_INIT_VIDEO);

  return recomp::RunProcess(Config(), exe.string(), game_dir, chosen == 1 ? "-classic" : "");
}
