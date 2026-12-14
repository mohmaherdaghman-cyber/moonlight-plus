//
//  MLPOverlayControls.m
//  Moonlight+
//

#import "MLPOverlayControls.h"
#import "MLPSettings.h"

static const CGFloat kButton = 44;
static const CGFloat kGap = 8;
static const CGFloat kIdleAlpha = 0.35;

@implementation MLPOverlayControls {
    NSTimer *_fadeTimer;
}

- (instancetype)init {
    CGFloat h = kButton * 3 + kGap * 2;
    if ((self = [super initWithFrame:CGRectMake(0, 0, kButton, h)])) {
        self.alpha = kIdleAlpha;
        NSArray *items = @[@[@"keyboard", @"Keyboard"], @[@"questionmark", @"Gestures help"], @[@"gearshape", @"Moonlight+ settings"]];
        for (NSUInteger i = 0; i < items.count; i++) {
            UIButtonConfiguration *cfg = [UIButtonConfiguration filledButtonConfiguration];
            cfg.image = [UIImage systemImageNamed:items[i][0]];
            cfg.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
            cfg.baseBackgroundColor = [UIColor colorWithWhite:0.1 alpha:0.85];
            cfg.baseForegroundColor = UIColor.whiteColor;
            UIButton *b = [UIButton buttonWithConfiguration:cfg primaryAction:nil];
            b.frame = CGRectMake(0, i * (kButton + kGap), kButton, kButton);
            b.tag = (NSInteger)i;
            b.accessibilityLabel = items[i][1];
            [b addTarget:self action:@selector(tapped:) forControlEvents:UIControlEventTouchUpInside];
            [b addTarget:self action:@selector(wake) forControlEvents:UIControlEventTouchDown];
            [self addSubview:b];
        }
        UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(dragged:)];
        [self addGestureRecognizer:pan];
    }
    return self;
}

- (void)wake {
    self.alpha = 0.95;
    [_fadeTimer invalidate];
    __weak typeof(self) weakSelf = self;
    _fadeTimer = [NSTimer scheduledTimerWithTimeInterval:3.0 repeats:NO block:^(NSTimer *t) {
        [UIView animateWithDuration:0.4 animations:^{ weakSelf.alpha = kIdleAlpha; }];
    }];
}

- (void)tapped:(UIButton *)b {
    [self wake];
    UIImpactFeedbackGenerator *g = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
    [g impactOccurred];
    switch (b.tag) {
        case 0: if (self.onKeyboard) self.onKeyboard(); break;
        case 1: if (self.onHelp) self.onHelp(); break;
        case 2: if (self.onSettings) self.onSettings(); break;
    }
}

- (void)dragged:(UIPanGestureRecognizer *)pan {
    [self wake];
    UIView *sv = self.superview;
    if (sv == nil) return;
    CGPoint t = [pan translationInView:sv];
    self.center = CGPointMake(self.center.x + t.x, self.center.y + t.y);
    [pan setTranslation:CGPointZero inView:sv];
    if (pan.state == UIGestureRecognizerStateEnded || pan.state == UIGestureRecognizerStateCancelled) {
        CGRect b = sv.bounds;
        [self clampInBounds:b];
        [MLPSettings shared].overlayPosition = CGPointMake(self.center.x / MAX(1, b.size.width), self.center.y / MAX(1, b.size.height));
    }
}

- (void)clampInBounds:(CGRect)bounds {
    UIEdgeInsets safe = self.superview.safeAreaInsets;
    CGFloat hw = self.bounds.size.width / 2, hh = self.bounds.size.height / 2;
    CGFloat x = MAX(bounds.origin.x + safe.left + hw + 4, MIN(CGRectGetMaxX(bounds) - safe.right - hw - 4, self.center.x));
    CGFloat y = MAX(bounds.origin.y + safe.top + hh + 4, MIN(CGRectGetMaxY(bounds) - safe.bottom - hh - 4, self.center.y));
    self.center = CGPointMake(x, y);
}

- (void)placeInBounds:(CGRect)bounds {
    CGPoint p = [MLPSettings shared].overlayPosition;
    self.center = CGPointMake(bounds.origin.x + p.x * bounds.size.width, bounds.origin.y + p.y * bounds.size.height);
    [self clampInBounds:bounds];
}

@end
