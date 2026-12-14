//
//  MLPScrollEngine.h
//  Moonlight+
//
//  Two-finger scrolling: finger movement -> high-resolution wheel events
//  (vertical and horizontal), with iOS-like momentum after lift-off.
//
//  MLPScrollMath is pure logic (no UIKit) so it can be unit-tested.
//

#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>

NS_ASSUME_NONNULL_BEGIN

// Wheel units per point of finger travel at speed 1.0 (120 units = one notch).
extern const double MLPScrollUnitsPerPoint;

@interface MLPScrollMath : NSObject

@property (nonatomic) double speed;      // multiplier
@property (nonatomic) BOOL natural;      // YES: content follows the fingers

// Converts a finger delta (points, screen axes) into whole wheel units to send now.
// Fractions are carried over to the next call so slow drags still scroll.
// vertical: positive = wheel up (Windows). horizontal: positive = wheel right.
- (void)consumeDelta:(CGPoint)delta vertical:(int *)outV horizontal:(int *)outH;
- (void)reset;

// Velocity tracking and momentum decay (points per second).
- (void)trackDelta:(CGPoint)delta dt:(double)dt;
@property (nonatomic, readonly) CGPoint velocity;
- (void)setVelocity:(CGPoint)v;
// Advances momentum by dt seconds; returns the delta to scroll. Velocity decays.
- (CGPoint)momentumStep:(double)dt;
- (BOOL)momentumFinished;

@end

@interface MLPScrollEngine : NSObject

+ (instancetype)shared;

- (void)beginAtPoint:(CGPoint)p timestamp:(NSTimeInterval)t;
- (void)moveToPoint:(CGPoint)p timestamp:(NSTimeInterval)t;
- (void)endAtTimestamp:(NSTimeInterval)t;
- (void)cancel;
- (void)stopMomentum;
@property (nonatomic, readonly) BOOL isScrolling;

@end

NS_ASSUME_NONNULL_END
