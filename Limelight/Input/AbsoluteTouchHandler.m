//
//  AbsoluteTouchHandler.m
//  Moonlight
//
//  Created by Cameron Gutman on 11/1/20.
//  Copyright © 2020 Moonlight Game Streaming Project. All rights reserved.
//
//  Moonlight+ changes: two-finger drag scrolls (vertical + horizontal, with
//  momentum), two-finger tap right-clicks, and the left button press is held
//  back for a moment so a second finger doesn't cause a stray click.
//

#import "AbsoluteTouchHandler.h"
#import "MLPScrollEngine.h"

#include <Limelight.h>

// How long the fingers must be stationary to start a right click
#define LONG_PRESS_ACTIVATION_DELAY 0.650f

// How far the finger can move before it cancels a right click
#define LONG_PRESS_ACTIVATION_DELTA 0.01f

// How long the double tap deadzone stays in effect between touch up and touch down
#define DOUBLE_TAP_DEAD_ZONE_DELAY 0.250f

// How far the finger can move before it can override the double tap deadzone
#define DOUBLE_TAP_DEAD_ZONE_DELTA 0.025f

// Moonlight+: how long we wait for a second finger before pressing the left button
#define PRESS_DEFER_DELAY 0.060f

// Moonlight+: two-finger tap limits
#define TWO_FINGER_TAP_MAX_DURATION 0.300f
#define TWO_FINGER_TAP_MAX_MOVE 12.0f

@implementation AbsoluteTouchHandler {
    StreamView* view;

    NSTimer* longPressTimer;
    UITouch* lastTouchDown;
    CGPoint lastTouchDownLocation;
    UITouch* lastTouchUp;
    CGPoint lastTouchUpLocation;

    // Moonlight+
    NSTimer* pressTimer;
    BOOL pressPending;
    BOOL leftDown;
    BOOL rightDown;
    BOOL twoFinger;
    BOOL twoFingerScrolling;
    BOOL twoFingerMoved;
    NSTimeInterval twoFingerStartTime;
    CGPoint twoFingerStartCentroid;
}

- (id)initWithView:(StreamView*)view {
    self = [self init];
    self->view = view;
    return self;
}

- (CGPoint)centroidOf:(NSSet*)allTouches {
    CGPoint sum = CGPointZero;
    NSUInteger n = 0;
    for (UITouch* t in allTouches) {
        if (t.phase == UITouchPhaseEnded || t.phase == UITouchPhaseCancelled) {
            continue;
        }
        CGPoint p = [t locationInView:view];
        sum.x += p.x;
        sum.y += p.y;
        n++;
    }
    return n > 0 ? CGPointMake(sum.x / n, sum.y / n) : CGPointZero;
}

- (void)flushPendingPress {
    [pressTimer invalidate];
    pressTimer = nil;
    if (pressPending) {
        pressPending = NO;
        leftDown = YES;
        LiSendMouseButtonEvent(BUTTON_ACTION_PRESS, BUTTON_LEFT);
    }
}

- (void)onPressTimer:(NSTimer*)timer {
    pressTimer = nil;
    [self flushPendingPress];
}

- (void)releaseButtons {
    if (leftDown) {
        LiSendMouseButtonEvent(BUTTON_ACTION_RELEASE, BUTTON_LEFT);
        leftDown = NO;
    }
    if (rightDown) {
        LiSendMouseButtonEvent(BUTTON_ACTION_RELEASE, BUTTON_RIGHT);
        rightDown = NO;
    }
}

- (void)onLongPressStart:(NSTimer*)timer {
    longPressTimer = nil;
    // Raise the left click (if any) and start a right click
    [pressTimer invalidate];
    pressTimer = nil;
    pressPending = NO;
    if (leftDown) {
        LiSendMouseButtonEvent(BUTTON_ACTION_RELEASE, BUTTON_LEFT);
        leftDown = NO;
    }
    LiSendMouseButtonEvent(BUTTON_ACTION_PRESS, BUTTON_RIGHT);
    rightDown = YES;
}

- (void)beginTwoFingerWithEvent:(UIEvent*)event {
    // Cancel the single-finger gesture that started a moment ago
    [longPressTimer invalidate];
    longPressTimer = nil;
    [pressTimer invalidate];
    pressTimer = nil;
    pressPending = NO;
    [self releaseButtons];

    twoFinger = YES;
    twoFingerScrolling = YES;
    twoFingerMoved = NO;
    twoFingerStartTime = event.timestamp;
    twoFingerStartCentroid = [self centroidOf:[event allTouches]];

    // Put the cursor between the fingers so Windows scrolls the window under them
    [view updateCursorLocation:twoFingerStartCentroid isMouse:NO];
    [[MLPScrollEngine shared] beginAtPoint:twoFingerStartCentroid timestamp:event.timestamp];
}

- (void)touchesBegan:(NSSet *)touches withEvent:(UIEvent *)event {
    NSUInteger count = [[event allTouches] count];

    if (count == 2 && !twoFinger) {
        [self beginTwoFingerWithEvent:event];
        return;
    }
    if (count > 2) {
        // Three or more fingers (e.g. the keyboard gesture): stop scrolling
        if (twoFingerScrolling) {
            [[MLPScrollEngine shared] cancel];
            twoFingerScrolling = NO;
        }
        twoFingerMoved = YES; // never turn this into a right click
        return;
    }
    if (count > 1 || twoFinger) {
        return;
    }

    // A new touch stops any scroll momentum
    [[MLPScrollEngine shared] stopMomentum];

    UITouch* touch = [touches anyObject];
    CGPoint touchLocation = [touch locationInView:view];

    // Don't reposition for finger down events within the deadzone. This makes double-clicking easier.
    if (touch.timestamp - lastTouchUp.timestamp > DOUBLE_TAP_DEAD_ZONE_DELAY ||
        sqrt(pow((touchLocation.x / view.bounds.size.width) - (lastTouchUpLocation.x / view.bounds.size.width), 2) +
             pow((touchLocation.y / view.bounds.size.height) - (lastTouchUpLocation.y / view.bounds.size.height), 2)) > DOUBLE_TAP_DEAD_ZONE_DELTA) {
        [view updateCursorLocation:touchLocation isMouse:NO];
    }

    // Press the left button a moment later, unless a second finger arrives first
    pressPending = YES;
    [pressTimer invalidate];
    pressTimer = [NSTimer scheduledTimerWithTimeInterval:PRESS_DEFER_DELAY
                                                  target:self
                                                selector:@selector(onPressTimer:)
                                                userInfo:nil
                                                 repeats:NO];

    // Start the long press timer
    [longPressTimer invalidate];
    longPressTimer = [NSTimer scheduledTimerWithTimeInterval:LONG_PRESS_ACTIVATION_DELAY
                                                      target:self
                                                    selector:@selector(onLongPressStart:)
                                                    userInfo:nil
                                                     repeats:NO];

    lastTouchDown = touch;
    lastTouchDownLocation = touchLocation;
}

- (void)touchesMoved:(NSSet *)touches withEvent:(UIEvent *)event {
    if (twoFinger) {
        if (twoFingerScrolling && [[event allTouches] count] == 2) {
            CGPoint c = [self centroidOf:[event allTouches]];
            if (hypot(c.x - twoFingerStartCentroid.x, c.y - twoFingerStartCentroid.y) > TWO_FINGER_TAP_MAX_MOVE) {
                twoFingerMoved = YES;
            }
            [[MLPScrollEngine shared] moveToPoint:c timestamp:event.timestamp];
        }
        return;
    }

    // Ignore touch move events with more than one finger
    if ([[event allTouches] count] > 1) {
        return;
    }

    UITouch* touch = [touches anyObject];
    CGPoint touchLocation = [touch locationInView:view];

    if (sqrt(pow((touchLocation.x / view.bounds.size.width) - (lastTouchDownLocation.x / view.bounds.size.width), 2) +
             pow((touchLocation.y / view.bounds.size.height) - (lastTouchDownLocation.y / view.bounds.size.height), 2)) > LONG_PRESS_ACTIVATION_DELTA) {
        // Moved too far since touch down. Cancel the long press timer.
        [longPressTimer invalidate];
        longPressTimer = nil;

        // It's a drag: press the button now, at the touch-down position
        [self flushPendingPress];
    }

    [view updateCursorLocation:touchLocation isMouse:NO];
}

- (void)touchesEnded:(NSSet *)touches withEvent:(UIEvent *)event {
    BOOL allEnded = [[event allTouches] count] == [touches count];

    if (twoFinger) {
        // As soon as one finger lifts, the scroll is over (momentum continues)
        if (twoFingerScrolling) {
            [[MLPScrollEngine shared] endAtTimestamp:event.timestamp];
            twoFingerScrolling = NO;
        }
        if (allEnded) {
            if (!twoFingerMoved && event.timestamp - twoFingerStartTime < TWO_FINGER_TAP_MAX_DURATION) {
                // Two-finger tap = right click
                [[MLPScrollEngine shared] stopMomentum];
                dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_HIGH, 0), ^{
                    LiSendMouseButtonEvent(BUTTON_ACTION_PRESS, BUTTON_RIGHT);
                    usleep(50 * 1000);
                    LiSendMouseButtonEvent(BUTTON_ACTION_RELEASE, BUTTON_RIGHT);
                });
            }
            twoFinger = NO;
        }
        return;
    }

    // Only fire this logic if all touches have ended
    if (allEnded) {
        // Cancel the long press timer
        [longPressTimer invalidate];
        longPressTimer = nil;

        if (pressPending) {
            // A quick tap: click now
            [pressTimer invalidate];
            pressTimer = nil;
            pressPending = NO;
            dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_HIGH, 0), ^{
                LiSendMouseButtonEvent(BUTTON_ACTION_PRESS, BUTTON_LEFT);
                usleep(30 * 1000);
                LiSendMouseButtonEvent(BUTTON_ACTION_RELEASE, BUTTON_LEFT);
            });
        }

        // Left button up on finger up, and the right one too in case of a long press
        [self releaseButtons];

        // Remember this last touch for touch-down deadzoning
        lastTouchUp = [touches anyObject];
        lastTouchUpLocation = [lastTouchUp locationInView:view];
    }
}

- (void)touchesCancelled:(NSSet *)touches withEvent:(UIEvent *)event {
    if (twoFinger) {
        // e.g. the pinch-to-zoom gesture took over: no scroll, no click
        [[MLPScrollEngine shared] cancel];
        twoFingerScrolling = NO;
        twoFingerMoved = YES;
        if ([[event allTouches] count] == [touches count]) {
            twoFinger = NO;
        }
        return;
    }
    [longPressTimer invalidate];
    longPressTimer = nil;
    [pressTimer invalidate];
    pressTimer = nil;
    pressPending = NO;
    [self releaseButtons];
}

@end
