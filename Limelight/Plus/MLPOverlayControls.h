//
//  MLPOverlayControls.h
//  Moonlight+
//
//  Small draggable, semi-transparent button column on top of the stream:
//  keyboard, gesture help ("?") and Moonlight+ settings.
//  (Milestone 3 replaces this with the full floating toolbar.)
//

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface MLPOverlayControls : UIView

@property (nonatomic, copy, nullable) void (^onKeyboard)(void);
@property (nonatomic, copy, nullable) void (^onHelp)(void);
@property (nonatomic, copy, nullable) void (^onSettings)(void);

- (void)placeInBounds:(CGRect)bounds;

@end

NS_ASSUME_NONNULL_END
