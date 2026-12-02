#import <UIKit/UIKit.h>
#import <SDL3/SDL.h>
#include <algorithm>
#include <cmath>
#include <cstdint>
#include <map>

extern "C" void RefrozenIosPostClick(int gx, int gy, bool right);
extern "C" void RefrozenIosHideCursor();
static bool g_hold_fired = false;

static SDL_WindowID ActiveGameWindowID() {
  int count = 0;
  SDL_Window** wins = SDL_GetWindows(&count);
  SDL_WindowID id = (wins && count > 0) ? SDL_GetWindowID(wins[0]) : 0;
  SDL_free(wins);
  return id;
}

static void PushSdlKey(SDL_Scancode sc, SDL_Keymod mod, bool down) {
  SDL_Event e{};
  e.type = down ? SDL_EVENT_KEY_DOWN : SDL_EVENT_KEY_UP;
  e.key.windowID = ActiveGameWindowID();
  e.key.scancode = sc;
  e.key.key = SDL_GetKeyFromScancode(sc, mod, false);
  e.key.mod = mod;
  e.key.down = down;
  SDL_PushEvent(&e);
}

static void TapKeyWithOptionalCtrl(SDL_Scancode sc, bool ctrl, bool dbl) {
  if (ctrl) PushSdlKey(SDL_SCANCODE_LCTRL, SDL_KMOD_LCTRL, true);
  PushSdlKey(sc, ctrl ? SDL_KMOD_LCTRL : SDL_KMOD_NONE, true);
  dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.04 * NSEC_PER_SEC)),
                 dispatch_get_main_queue(), ^{
    PushSdlKey(sc, ctrl ? SDL_KMOD_LCTRL : SDL_KMOD_NONE, false);
    if (ctrl) PushSdlKey(SDL_SCANCODE_LCTRL, SDL_KMOD_NONE, false);
  });
  if (dbl && !ctrl) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.05 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
      PushSdlKey(sc, SDL_KMOD_NONE, true);
      PushSdlKey(sc, SDL_KMOD_NONE, false);
    });
  }
}

struct FingerInfo { float x, y, start_x, start_y; };
static std::map<int64_t, FingerInfo> g_fingers;
static bool g_one_finger_active = false;
static bool g_is_dragging = false;
static bool g_left_btn_held = false;
static bool g_two_finger_pan = false;
static bool g_three_finger_zoom = false;
static float g_three_finger_last_dist = 0.0f;
static float g_two_finger_last_x = 0.5f, g_two_finger_last_y = 0.5f;
static bool g_smart_mode = true;
static uint64_t g_last_single_tap_ms = 0;
static uint64_t g_pending_tap_token = 0;
static float g_last_single_tap_x = 0.0f, g_last_single_tap_y = 0.0f;
static uint8_t g_pan_keys = 0;
static uint64_t g_pan_watchdog_token = 0;

static void UpdatePanArrows(uint8_t new_mask) {
  const SDL_Scancode scs[4] = {SDL_SCANCODE_LEFT, SDL_SCANCODE_RIGHT, SDL_SCANCODE_UP, SDL_SCANCODE_DOWN};
  for (int i = 0; i < 4; i++) {
    bool was = (g_pan_keys >> i) & 1, now = (new_mask >> i) & 1;
    if (was != now) PushSdlKey(scs[i], SDL_KMOD_NONE, now);
  }
  g_pan_keys = new_mask;
}

static void MapScreenToGame43(float nx, float ny, int mw, int mh, int* out_x, int* out_y, float* out_gx_norm, float* out_gy_norm) {
  CGRect bounds = [UIScreen mainScreen].bounds;
  float sw = bounds.size.width, sh = bounds.size.height;
  if (sw < sh) std::swap(sw, sh);
  float aspect = (mw > 0 && mh > 0) ? (float(mw) / float(mh)) : (4.0f / 3.0f);
  float game_w = std::min(sw, sh * aspect);
  float left_margin = std::max(0.0f, (sw - game_w) * 0.5f);
  float gxn = std::clamp((nx * sw - left_margin) / std::max(1.0f, game_w), 0.0f, 1.0f);
  float gyn = std::clamp(ny, 0.0f, 1.0f);
  *out_x = int(gxn * mw);
  *out_y = int(gyn * mh);
  if (out_gx_norm) *out_gx_norm = gxn;
  if (out_gy_norm) *out_gy_norm = gyn;
}

static bool IsGameUiArea(float gxn, float gyn) {
  (void)gxn;
  return (gyn < 0.055f) || (gyn > 0.74f);
}

extern "C" bool RefrozenIosHandleFinger(uint32_t type, int64_t finger_id, float x, float y,
                                        float dx, float dy, int* out_x, int* out_y,
                                        uint32_t* out_msg, int* out_wheel) {
  (void)dx; (void)dy;
  *out_msg = 0; *out_wheel = 0;
  int mw = *out_x > 0 ? *out_x : 800, mh = *out_y > 0 ? *out_y : 600;

  if (type == SDL_EVENT_FINGER_DOWN) {
    g_fingers[finger_id] = {x, y, x, y};
    if (g_fingers.size() == 1) {
      // Ako je iz nekog razloga ostao otvoren LBUTTON, zatvori ga pre novog dodira
      if (g_left_btn_held) {
        g_left_btn_held = false;
        MapScreenToGame43(x, y, mw, mh, out_x, out_y, nullptr, nullptr);
        *out_msg = 0x0202;
      }
      g_one_finger_active = true;
      g_is_dragging = false;
      g_two_finger_pan = false;
      g_three_finger_zoom = false;
      float gxn = 0, gyn = 0;
      MapScreenToGame43(x, y, mw, mh, out_x, out_y, &gxn, &gyn);
      g_hold_fired = false;
      if (!g_smart_mode || IsGameUiArea(gxn, gyn)) {
        g_is_dragging = true;
        g_left_btn_held = true;
        *out_msg = 0x0201;
      } else {
        uint64_t hold_tok = ++g_pending_tap_token;
        int hgx = *out_x, hgy = *out_y;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.22 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
          if (g_pending_tap_token != hold_tok || !g_one_finger_active || g_is_dragging) return;
          g_hold_fired = true;
          g_last_single_tap_ms = 0;
          RefrozenIosPostClick(hgx, hgy, true); // Hold = Desni klik!
        });
      }
      return true;
    } else if (g_fingers.size() == 2) {
      bool need_up = g_left_btn_held;
      g_one_finger_active = false;
      g_is_dragging = false;
      g_left_btn_held = false;
      g_two_finger_pan = true;
      g_three_finger_zoom = false;
      auto it = g_fingers.begin(); FingerInfo f1 = it->second; ++it; FingerInfo f2 = it->second;
      g_two_finger_last_x = (f1.x + f2.x) * 0.5f;
      g_two_finger_last_y = (f1.y + f2.y) * 0.5f;
      if (need_up) {
        MapScreenToGame43(f1.x, f1.y, mw, mh, out_x, out_y, nullptr, nullptr);
        *out_msg = 0x0202;
        return true;
      }
      return false;
    } else if (g_fingers.size() >= 3) {
      g_two_finger_pan = false;
      g_three_finger_zoom = true;
      UpdatePanArrows(0);
      auto it = g_fingers.begin(); FingerInfo f1 = it->second; ++it; FingerInfo f2 = it->second; ++it; FingerInfo f3 = it->second;
      float cx = (f1.x + f2.x + f3.x) / 3.0f, cy = (f1.y + f2.y + f3.y) / 3.0f;
      g_three_finger_last_dist = (std::hypot(f1.x - cx, f1.y - cy) + std::hypot(f2.x - cx, f2.y - cy) + std::hypot(f3.x - cx, f3.y - cy)) / 3.0f;
      return false;
    }
  } else if (type == SDL_EVENT_FINGER_MOTION) {
    auto it = g_fingers.find(finger_id);
    if (it != g_fingers.end()) { it->second.x = x; it->second.y = y; }
    if (g_three_finger_zoom && g_fingers.size() >= 3) {
      auto f_it = g_fingers.begin(); FingerInfo f1 = f_it->second; ++f_it; FingerInfo f2 = f_it->second; ++f_it; FingerInfo f3 = f_it->second;
      float cx = (f1.x + f2.x + f3.x) / 3.0f, cy = (f1.y + f2.y + f3.y) / 3.0f;
      float dist = (std::hypot(f1.x - cx, f1.y - cy) + std::hypot(f2.x - cx, f2.y - cy) + std::hypot(f3.x - cx, f3.y - cy)) / 3.0f;
      if (std::fabs(dist - g_three_finger_last_dist) > 0.008f) {
        *out_wheel = (dist > g_three_finger_last_dist) ? 120 : -120;
        g_three_finger_last_dist = dist;
        MapScreenToGame43(cx, cy, mw, mh, out_x, out_y, nullptr, nullptr);
        return true;
      }
      return false;
    }
    if (g_two_finger_pan && g_fingers.size() == 2) {
      auto f_it = g_fingers.begin(); FingerInfo f1 = f_it->second; ++f_it; FingerInfo f2 = f_it->second;
      float mid_x = (f1.x + f2.x) * 0.5f;
      float mid_y = (f1.y + f2.y) * 0.5f;
      float pdx = mid_x - g_two_finger_last_x;
      float pdy = mid_y - g_two_finger_last_y;
      uint8_t mask = (pdx > 0.0025f ? 1 : (pdx < -0.0025f ? 2 : 0)) | (pdy > 0.0025f ? 4 : (pdy < -0.0025f ? 8 : 0));
      if (std::fabs(pdx) > 0.0025f) g_two_finger_last_x = mid_x;
      if (std::fabs(pdy) > 0.0025f) g_two_finger_last_y = mid_y;
      UpdatePanArrows(mask);
      uint64_t ptok = ++g_pan_watchdog_token;
      dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.08 * NSEC_PER_SEC)),
                     dispatch_get_main_queue(), ^{
        if (g_pan_watchdog_token == ptok) UpdatePanArrows(0);
      });
      return false;
    }
    if (g_one_finger_active && g_fingers.size() == 1 && it != g_fingers.end()) {
      float moved = std::hypot(x - it->second.start_x, y - it->second.start_y);
      if (!g_is_dragging && moved > 0.022f) {
        g_pending_tap_token++;
        g_is_dragging = true;
        g_left_btn_held = true;
        MapScreenToGame43(it->second.start_x, it->second.start_y, mw, mh, out_x, out_y, nullptr, nullptr);
        *out_msg = 0x0201;
        return true;
      }
      MapScreenToGame43(x, y, mw, mh, out_x, out_y, nullptr, nullptr);
      return true;
    }
  } else if (type == SDL_EVENT_FINGER_UP) {
    auto it = g_fingers.find(finger_id);
    FingerInfo info = (it != g_fingers.end()) ? it->second : FingerInfo{x, y, x, y};
    g_fingers.erase(finger_id);

    if (g_fingers.size() != 2 && g_two_finger_pan) {
      g_two_finger_pan = false;
      g_pan_watchdog_token++;
      UpdatePanArrows(0);
    }
    if (g_fingers.empty()) {
      g_two_finger_pan = false;
      g_three_finger_zoom = false;
      g_pan_watchdog_token++;
      UpdatePanArrows(0);
    }
    if (g_one_finger_active && g_fingers.empty()) {
      g_one_finger_active = false;
      g_pending_tap_token++;
      MapScreenToGame43(x, y, mw, mh, out_x, out_y, nullptr, nullptr);
      if (g_hold_fired) {
        g_hold_fired = false;
        return false;
      }
      if (g_is_dragging || g_left_btn_held) {
        g_is_dragging = false;
        g_left_btn_held = false;
        *out_msg = 0x0202;
        return true;
      }
      uint64_t now_ms = SDL_GetTicks();
      float tap_dist = std::hypot(info.start_x - g_last_single_tap_x, info.start_y - g_last_single_tap_y);
      bool is_double_tap = g_smart_mode && ((now_ms - g_last_single_tap_ms) < 300) && (tap_dist < 0.06f);

      if (is_double_tap) {
        g_last_single_tap_ms = 0;
        MapScreenToGame43(info.start_x, info.start_y, mw, mh, out_x, out_y, nullptr, nullptr);
        *out_msg = 0x0204; // 2 brza tapa = Desni klik!
        return true;
      }

      if (!g_smart_mode) {
        int lgx = 0, lgy = 0;
        MapScreenToGame43(info.start_x, info.start_y, mw, mh, &lgx, &lgy, nullptr, nullptr);
        RefrozenIosPostClick(lgx, lgy, false);
        return false;
      }

      // Odlozi cist levi klik za 175ms (bez laznih FINGER dogadjaja!)
      g_last_single_tap_ms = now_ms;
      g_last_single_tap_x = info.start_x;
      g_last_single_tap_y = info.start_y;
      uint64_t my_token = ++g_pending_tap_token;
      int lgx = 0, lgy = 0;
      MapScreenToGame43(info.start_x, info.start_y, mw, mh, &lgx, &lgy, nullptr, nullptr);
      dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.175 * NSEC_PER_SEC)),
                     dispatch_get_main_queue(), ^{
        if (g_pending_tap_token != my_token) return;
        RefrozenIosPostClick(lgx, lgy, false); // Cist levi klik!
      });
      return false;
    }
    // Ako je podignut prst dok je drag bio aktivan a nije vise 1 prst, obavezno otpusti LBUTTON
    if (g_left_btn_held && g_fingers.empty()) {
      g_left_btn_held = false;
      g_is_dragging = false;
      MapScreenToGame43(x, y, mw, mh, out_x, out_y, nullptr, nullptr);
      *out_msg = 0x0202;
      return true;
    }
  }
  return false;
}

@interface RefrozenHudOverlay : UIView <UITextFieldDelegate>
@property (nonatomic, assign) BOOL hpToggled;
@property (nonatomic, assign) int savedGroupsMask;
@property (nonatomic, assign) BOOL groupsExpanded;
@property (nonatomic, strong) UIButton *groupsToggleBtn;
@property (nonatomic, strong) NSMutableArray<UIButton *> *groupBtns;
@property (nonatomic, strong) UIButton *baseBtn;
@property (nonatomic, strong) UIButton *hpBtn;
@property (nonatomic, assign) NSTimeInterval lastGroupTapTime;
@property (nonatomic, assign) int lastGroupTapped;
@property (nonatomic, strong) UITextField *hiddenField;
@end

@implementation RefrozenHudOverlay

- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
  UIView *hit = [super hitTest:point withEvent:event];
  return (hit == self) ? nil : hit;
}

- (UIButton *)makeWc3Btn:(NSString *)title frame:(CGRect)f fontSize:(CGFloat)sz {
  UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
  b.frame = f;
  b.backgroundColor = [UIColor colorWithRed:0.08 green:0.07 blue:0.06 alpha:0.74];
  b.layer.borderColor = [UIColor colorWithRed:0.78 green:0.62 blue:0.22 alpha:0.95].CGColor;
  b.layer.borderWidth = 1.8;
  b.layer.cornerRadius = 6.0;
  [b setTitle:title forState:UIControlStateNormal];
  [b setTitleColor:[UIColor colorWithRed:0.98 green:0.84 blue:0.35 alpha:1.0] forState:UIControlStateNormal];
  b.titleLabel.font = [UIFont fontWithName:@"TimesNewRomanPS-BoldMT" size:sz] ?: [UIFont boldSystemFontOfSize:sz];
  return b;
}

- (instancetype)initWithFrame:(CGRect)frame {
  if (self = [super initWithFrame:frame]) {
    self.backgroundColor = [UIColor clearColor];
    CGFloat H = frame.size.height;
    // Slobodna visina iznad donjeg WC3 panela (do ~73% ekrana)
    CGFloat playableH = H * 0.72f;
    CGFloat w = 52.0, h = 40.0, lx = 10.0, gap = 8.0, extraGap = 16.0;

    // Leva strana: fiksni BASE i HP iznad sklopivog I-V menija
    self.groupsExpanded = NO;
    self.groupBtns = [NSMutableArray arrayWithCapacity:5];

    self.baseBtn = [self makeWc3Btn:@"BASE" frame:CGRectMake(lx, 52.0, w, h) fontSize:12.5];
    [self.baseBtn addTarget:self action:@selector(onBase:) forControlEvents:UIControlEventTouchUpInside];
    [self addSubview:self.baseBtn];

    self.hpBtn = [self makeWc3Btn:@"HP" frame:CGRectMake(lx, 52.0, w, h) fontSize:13.0];
    [self.hpBtn addTarget:self action:@selector(onHp:) forControlEvents:UIControlEventTouchUpInside];
    [self addSubview:self.hpBtn];

    self.groupsToggleBtn = [self makeWc3Btn:@"I-V" frame:CGRectMake(lx, 52.0, w, h) fontSize:13.5];
    [self.groupsToggleBtn addTarget:self action:@selector(onToggleGroups:) forControlEvents:UIControlEventTouchUpInside];
    [self addSubview:self.groupsToggleBtn];

    NSArray<NSString *> *romans = @[@"I", @"II", @"III", @"IV", @"V"];
    for (int i = 0; i < 5; i++) {
      UIButton *g = [self makeWc3Btn:romans[i] frame:CGRectMake(lx, 52.0, w, h) fontSize:15.5];
      g.tag = i;
      [g addTarget:self action:@selector(onGroup:) forControlEvents:UIControlEventTouchUpInside];
      UILongPressGestureRecognizer *lp = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(onHold:)];
      lp.minimumPressDuration = 0.35;
      [g addGestureRecognizer:lp];
      [self addSubview:g];
      [self.groupBtns addObject:g];
    }

    [self layoutLeftButtons];
    [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:[NSOperationQueue mainQueue] usingBlock:^(NSNotification *n) {
      (void)n;
      g_fingers.clear(); g_one_finger_active = false; g_is_dragging = false; g_left_btn_held = false;
      g_two_finger_pan = false; g_three_finger_zoom = false; UpdatePanArrows(0);
    }];

    // Desna strana: IDLE, KB, ESC centrirani po sredini slobodnog dela stranice
    CGFloat rx = frame.size.width - w - 10.0;
    CGFloat totalRightH = (4 * h) + (3 * gap);
    CGFloat ry = MAX(40.0f, (playableH - totalRightH) * 0.5f + 14.0f);

    UIButton *idle = [self makeWc3Btn:@"IDLE" frame:CGRectMake(rx, ry, w, h) fontSize:12.5];
    idle.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
    [idle addTarget:self action:@selector(onIdle:) forControlEvents:UIControlEventTouchUpInside];
    [self addSubview:idle];
    ry += h + gap;

    UIButton *tabBtn = [self makeWc3Btn:@"TAB" frame:CGRectMake(rx, ry, w, h) fontSize:12.5];
    tabBtn.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
    [tabBtn addTarget:self action:@selector(onTab:) forControlEvents:UIControlEventTouchUpInside];
    [self addSubview:tabBtn];
    ry += h + gap;

    UIButton *kb = [self makeWc3Btn:@"KB" frame:CGRectMake(rx, ry, w, h) fontSize:13.0];
    kb.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
    [kb addTarget:self action:@selector(onKb:) forControlEvents:UIControlEventTouchUpInside];
    [self addSubview:kb];
    ry += h + gap;

    UIButton *esc = [self makeWc3Btn:@"ESC" frame:CGRectMake(rx, ry, w, h) fontSize:12.5];
    esc.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
    [esc addTarget:self action:@selector(onEsc:) forControlEvents:UIControlEventTouchUpInside];
    [self addSubview:esc];

    self.hiddenField = [[UITextField alloc] initWithFrame:CGRectMake(-100, -100, 10, 10)];
    self.hiddenField.autocorrectionType = UITextAutocorrectionTypeNo;
    self.hiddenField.autocapitalizationType = UITextAutocapitalizationTypeNone;
    self.hiddenField.returnKeyType = UIReturnKeyDone;
    self.hiddenField.delegate = self;
    [self addSubview:self.hiddenField];
  }
  return self;
}

- (void)layoutLeftButtons {
  CGFloat w = 52.0, h = 40.0, lx = 10.0, gap = 8.0, extraGap = 16.0;
  CGFloat y = 52.0;

  self.baseBtn.frame = CGRectMake(lx, y, w, h);
  y += h + gap;
  self.hpBtn.frame = CGRectMake(lx, y, w, h);
  y += h + extraGap;

  self.groupsToggleBtn.frame = CGRectMake(lx, y, w, h);
  self.groupsToggleBtn.backgroundColor = self.groupsExpanded
      ? [UIColor colorWithRed:0.25 green:0.18 blue:0.05 alpha:0.95]
      : [UIColor colorWithRed:0.08 green:0.07 blue:0.06 alpha:0.74];
  y += h + gap;

  for (int i = 0; i < 5; i++) {
    bool isSaved = ((self.savedGroupsMask >> i) & 1) != 0;
    bool show = self.groupsExpanded || isSaved;
    UIButton *g = self.groupBtns[i];
    g.hidden = !show;
    if (show) {
      g.frame = CGRectMake(lx, y, w, h);
      y += h + gap;
    }
  }
}

- (void)layoutSubviews {
  [super layoutSubviews];
  [self layoutLeftButtons];
  static CGSize s_lastSz = CGSizeZero;
  if (!CGSizeEqualToSize(s_lastSz, self.bounds.size)) {
    s_lastSz = self.bounds.size;
    g_fingers.clear(); g_one_finger_active = false; g_is_dragging = false; g_left_btn_held = false;
    g_two_finger_pan = false; g_three_finger_zoom = false; UpdatePanArrows(0);
  }
}

- (void)onToggleGroups:(UIButton *)s {
  (void)s;
  self.groupsExpanded = !self.groupsExpanded;
  [self layoutLeftButtons];
}

- (void)onBase:(UIButton *)s { (void)s; TapKeyWithOptionalCtrl(SDL_SCANCODE_BACKSPACE, false, false); }
- (void)onIdle:(UIButton *)s { (void)s; TapKeyWithOptionalCtrl(SDL_SCANCODE_F8, false, false); }
- (void)onTab:(UIButton *)s { (void)s; TapKeyWithOptionalCtrl(SDL_SCANCODE_TAB, false, false); }
- (void)onEsc:(UIButton *)s { (void)s; TapKeyWithOptionalCtrl(SDL_SCANCODE_ESCAPE, false, false); }

- (void)onSmart:(UIButton *)s {
  g_smart_mode = !g_smart_mode;
  [s setTitle:(g_smart_mode ? @"SMART" : @"L-CLK") forState:UIControlStateNormal];
  s.backgroundColor = g_smart_mode
      ? [UIColor colorWithRed:0.10 green:0.32 blue:0.55 alpha:0.95]
      : [UIColor colorWithRed:0.08 green:0.07 blue:0.06 alpha:0.74];
}

- (void)onGroup:(UIButton *)s {
  int idx = (int)s.tag;
  SDL_Scancode sc = (SDL_Scancode)(SDL_SCANCODE_1 + idx);
  NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
  bool dbl = (self.lastGroupTapped == idx) && ((now - self.lastGroupTapTime) < 0.35);
  self.lastGroupTapped = idx; self.lastGroupTapTime = now;
  if (((self.savedGroupsMask >> idx) & 1) == 0) {
    self.savedGroupsMask |= (1 << idx);
    [self layoutLeftButtons];
    s.backgroundColor = [UIColor colorWithRed:0.25 green:0.18 blue:0.05 alpha:0.95];
    TapKeyWithOptionalCtrl(sc, true, false);
  } else {
    TapKeyWithOptionalCtrl(sc, false, dbl);
  }
}

- (void)onHold:(UILongPressGestureRecognizer *)gr {
  if (gr.state != UIGestureRecognizerStateBegan) return;
  UIButton *s = (UIButton *)gr.view;
  int idx = (int)s.tag;
  self.savedGroupsMask |= (1 << idx);
  s.backgroundColor = [UIColor colorWithRed:0.25 green:0.18 blue:0.05 alpha:0.95];
  TapKeyWithOptionalCtrl((SDL_Scancode)(SDL_SCANCODE_1 + idx), true, false);
}

- (void)onHp:(UIButton *)s {
  self.hpToggled = !self.hpToggled;
  PushSdlKey(SDL_SCANCODE_LALT, self.hpToggled ? SDL_KMOD_LALT : SDL_KMOD_NONE, self.hpToggled);
  s.backgroundColor = self.hpToggled
      ? [UIColor colorWithRed:0.35 green:0.24 blue:0.06 alpha:0.95]
      : [UIColor colorWithRed:0.08 green:0.07 blue:0.06 alpha:0.74];
}

- (void)onKb:(UIButton *)s {
  (void)s;
  if ([self.hiddenField isFirstResponder]) [self.hiddenField resignFirstResponder];
  else { self.hiddenField.text = @" "; [self.hiddenField becomeFirstResponder]; }
}

- (BOOL)textField:(UITextField *)tf shouldChangeCharactersInRange:(NSRange)range replacementString:(NSString *)str {
  (void)tf; (void)range;
  if (str.length == 0) { TapKeyWithOptionalCtrl(SDL_SCANCODE_BACKSPACE, false, false); return NO; }
  for (NSUInteger i = 0; i < str.length; i++) {
    unichar ch = [str characterAtIndex:i];
    SDL_Scancode sc = SDL_SCANCODE_UNKNOWN; SDL_Keymod mod = SDL_KMOD_NONE;
    if (ch >= 'a' && ch <= 'z') sc = (SDL_Scancode)(SDL_SCANCODE_A + (ch - 'a'));
    else if (ch >= 'A' && ch <= 'Z') { sc = (SDL_Scancode)(SDL_SCANCODE_A + (ch - 'A')); mod = SDL_KMOD_LSHIFT; }
    else if (ch >= '1' && ch <= '9') sc = (SDL_Scancode)(SDL_SCANCODE_1 + (ch - '1'));
    else if (ch == '0') sc = SDL_SCANCODE_0;
    else if (ch == ' ') sc = SDL_SCANCODE_SPACE;
    else if (ch == '-') sc = SDL_SCANCODE_MINUS;
    else if (ch == '_') { sc = SDL_SCANCODE_MINUS; mod = SDL_KMOD_LSHIFT; }
    else if (ch == '.') sc = SDL_SCANCODE_PERIOD;
    if (sc != SDL_SCANCODE_UNKNOWN) {
      if (mod == SDL_KMOD_LSHIFT) PushSdlKey(SDL_SCANCODE_LSHIFT, SDL_KMOD_LSHIFT, true);
      PushSdlKey(sc, mod, true); PushSdlKey(sc, mod, false);
      if (mod == SDL_KMOD_LSHIFT) PushSdlKey(SDL_SCANCODE_LSHIFT, SDL_KMOD_NONE, false);
    }
  }
  return NO;
}

- (BOOL)textFieldShouldReturn:(UITextField *)tf {
  TapKeyWithOptionalCtrl(SDL_SCANCODE_RETURN, false, false);
  [tf resignFirstResponder];
  return NO;
}
@end

static RefrozenHudOverlay *g_hud = nil;

static void EnsureHudAttached() {
  UIWindow *win = nil;
  for (UIScene *sc in [UIApplication sharedApplication].connectedScenes) {
    if ([sc isKindOfClass:[UIWindowScene class]]) {
      for (UIWindow *w in ((UIWindowScene *)sc).windows) {
        if (w.isKeyWindow) { win = w; break; }
      }
    }
  }
  if (!win) return;
  if (!g_hud) {
    g_hud = [[RefrozenHudOverlay alloc] initWithFrame:win.bounds];
    g_hud.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
  }
  if (g_hud.superview != win) {
    g_hud.frame = win.bounds;
    [win addSubview:g_hud];
  }
  [win bringSubviewToFront:g_hud];
}

extern "C" void RefrozenIosInitHud(void* sdl_window) {
  (void)sdl_window;
  dispatch_async(dispatch_get_main_queue(), ^{
    EnsureHudAttached();
    static dispatch_once_t once;
    dispatch_once(&once, ^{
      [NSTimer scheduledTimerWithTimeInterval:0.5 repeats:YES block:^(NSTimer * _Nonnull t) {
        (void)t;
        EnsureHudAttached();
      }];
    });
  });
}
