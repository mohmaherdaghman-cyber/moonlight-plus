//
//  MLPScrollEngine.m
//  Moonlight+
//

#import "MLPScrollEngine.h"
#import "MLPSettings.h"
#import <QuartzCore/QuartzCore.h>
#include <Limelight.h>
#include <math.h>

const double MLPScrollUnitsPerPoint = 3.0;

// Same feel as UIScrollViewDecelerationRateNormal (0.998 per millisecond)
static const double kDecelPerMs = 0.998;
static const double kMinMomentumSpeed = 40.0;   // pt/s to start / keep momentum
static const double kMaxPauseBeforeLift = 0.06; // s: finger paused -> no momentum

@implementation MLPScrollMath {
    double _accV, _accH;
    CGPoint _velocity;
}

- (instancetype)init {
    if ((self = [super init])) {
        _speed = 1.0;
        _natural = YES;
    }
    return self;
}

- (void)reset {
    _accV = 0;
    _accH = 0;
    _velocity = CGPointZero;
}

- (void)consumeDelta:(CGPoint)delta vertical:(int *)outV horizontal:(int *)outH {
    double sign = _natural ? 1.0 : -1.0;
    // Finger down (dy > 0) with natural scrolling moves content down = wheel up (+).
    _accV += sign * delta.y * MLPScrollUnitsPerPoint * _speed;
    // Finger left (dx < 0) with natural scrolling moves content left = wheel right (+).
    _accH += -sign * delta.x * MLPScrollUnitsPerPoint * _speed;

    int v = (int)trunc(_accV);
    int h = (int)trunc(_accH);
    // Clamp to what fits in a short
    v = MAX(-32000, MIN(32000, v));
    h = MAX(-32000, MIN(32000, h));
    _accV -= v;
    _accH -= h;
    if (outV) *outV = v;
    if (outH) *outH = h;
}

- (void)trackDelta:(CGPoint)delta dt:(double)dt {
    if (dt <= 0.0005) return;
    CGPoint inst = CGPointMake(delta.x / dt, delta.y / dt);
    _velocity = CGPointMake(_velocity.x * 0.5 + inst.x * 0.5, _velocity.y * 0.5 + inst.y * 0.5);
}

- (CGPoint)velocity { return _velocity; }
- (void)setVelocity:(CGPoint)v { _velocity = v; }

- (CGPoint)momentumStep:(double)dt {
    CGPoint d = CGPointMake(_velocity.x * dt, _velocity.y * dt);
    double f = pow(kDecelPerMs, dt * 1000.0);
    _velocity = CGPointMake(_velocity.x * f, _velocity.y * f);
    return d;
}

- (BOOL)momentumFinished {
    return hypot(_velocity.x, _velocity.y) < kMinMomentumSpeed;
}

@end

@implementation MLPScrollEngine {
    MLPScrollMath *_math;
    CGPoint _last;
    NSTimeInterval _lastT;
    CADisplayLink *_link;
    CFTimeInterval _linkLast;
    CFTimeInterval _momentumStart;
    BOOL _active;
}

+ (instancetype)shared {
    static MLPScrollEngine *e;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ e = [[MLPScrollEngine alloc] init]; });
    return e;
}

- (instancetype)init {
    if ((self = [super init])) {
        _math = [[MLPScrollMath alloc] init];
    }
    return self;
}

- (BOOL)isScrolling { return _active || _link != nil; }

- (void)loadSettings {
    MLPSettings *s = [MLPSettings shared];
    _math.speed = s.scrollSpeed;
    _math.natural = s.naturalScrolling;
}

- (void)send:(CGPoint)delta {
    int v = 0, h = 0;
    [_math consumeDelta:delta vertical:&v horizontal:&h];
    if (v != 0) LiSendHighResScrollEvent((short)v);
    if (h != 0) LiSendHighResHScrollEvent((short)h);
}

- (void)beginAtPoint:(CGPoint)p timestamp:(NSTimeInterval)t {
    [self stopMomentum];
    [self loadSettings];
    [_math reset];
    _last = p;
    _lastT = t;
    _active = YES;
}

- (void)moveToPoint:(CGPoint)p timestamp:(NSTimeInterval)t {
    if (!_active) {
        [self beginAtPoint:p timestamp:t];
        return;
    }
    CGPoint d = CGPointMake(p.x - _last.x, p.y - _last.y);
    if (d.x == 0 && d.y == 0) return;
    [_math trackDelta:d dt:t - _lastT];
    [self send:d];
    _last = p;
    _lastT = t;
}

- (void)endAtTimestamp:(NSTimeInterval)t {
    if (!_active) return;
    _active = NO;
    if (![MLPSettings shared].scrollMomentum || t - _lastT > kMaxPauseBeforeLift || [_math momentumFinished]) {
        [_math setVelocity:CGPointZero];
        return;
    }
    _link = [CADisplayLink displayLinkWithTarget:self selector:@selector(tick:)];
    if (@available(iOS 15.0, *)) {
        _link.preferredFrameRateRange = CAFrameRateRangeMake(60, 120, 120);
    }
    _linkLast = 0;
    _momentumStart = CACurrentMediaTime();
    [_link addToRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
}

- (void)tick:(CADisplayLink *)link {
    CFTimeInterval now = link.timestamp;
    if (_linkLast == 0) { _linkLast = now; return; }
    double dt = MIN(0.05, now - _linkLast);
    _linkLast = now;
    [self send:[_math momentumStep:dt]];
    if ([_math momentumFinished] || CACurrentMediaTime() - _momentumStart > 4.0) {
        [self stopMomentum];
    }
}

- (void)cancel {
    _active = NO;
    [self stopMomentum];
}

- (void)stopMomentum {
    [_link invalidate];
    _link = nil;
}

@end
