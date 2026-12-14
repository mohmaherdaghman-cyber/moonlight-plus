//
//  MLPKeyboardAccessoryBar.h
//  Moonlight+
//
//  Bar above the on-screen keyboard: sticky Ctrl/Alt/Shift/Win
//  (tap = once, double-tap = lock), special keys, F1-F12 and
//  user-editable shortcut chips (long-press a chip to edit).
//

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@class MLPTextInputProxy;

@interface MLPKeyboardAccessoryBar : UIInputView

- (instancetype)initWithProxy:(MLPTextInputProxy *)proxy;
- (void)reloadChips;

@end

NS_ASSUME_NONNULL_END
