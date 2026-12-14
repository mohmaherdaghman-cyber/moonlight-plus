//
//  MLPSettings.h
//  Moonlight+
//
//  Moonlight+ specific settings, stored in the app's own NSUserDefaults
//  (inside the app container, so it works standalone and in LiveContainer).
//

#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>

NS_ASSUME_NONNULL_BEGIN

extern NSNotificationName const MLPSettingsDidChangeNotification;

@interface MLPSettings : NSObject

+ (instancetype)shared;

// Scrolling
@property (nonatomic) float scrollSpeed;          // 0.25 ... 4.0, default 1.0
@property (nonatomic) BOOL naturalScrolling;      // default YES (content follows the fingers)
@property (nonatomic) BOOL scrollMomentum;        // default YES

// Keyboard
@property (nonatomic) BOOL autocorrect;           // default YES
@property (nonatomic) BOOL autocapitalize;        // default NO
@property (nonatomic) NSInteger keyboardFingerCount; // 3 ... 5, default 3

// Shortcut chips on the keyboard bar, each "Name=Combo", e.g. "Copy=Ctrl+C"
@property (nonatomic, copy) NSArray<NSString *> *shortcutChips;
+ (NSArray<NSString *> *)defaultShortcutChips;

// UI
@property (nonatomic) BOOL cheatSheetShown;
@property (nonatomic) CGPoint overlayPosition;    // normalized 0..1, default top-right

- (void)notifyChanged;

@end

NS_ASSUME_NONNULL_END
