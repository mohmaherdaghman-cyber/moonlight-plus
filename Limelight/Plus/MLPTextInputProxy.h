//
//  MLPTextInputProxy.h
//  Moonlight+
//
//  An invisible UITextView that owns the iPad on-screen keyboard.
//
//  Everything the keyboard commits (typing, autocorrect replacements,
//  predictive text, dictation, paste, IME composition) is diffed against
//  what we already sent, and the difference goes to the PC as Backspaces
//  plus UTF-8 text. That makes any language work (Arabic, English, emoji)
//  whatever keyboard layout Windows is using.
//

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface MLPTextInputProxy : UITextView <UITextViewDelegate>

- (instancetype)init;

- (void)showKeyboard;
- (void)hideKeyboard;
- (void)toggleKeyboard;
@property (nonatomic, readonly) BOOL keyboardVisible;

// Re-reads autocorrect / capitalization settings.
- (void)applySettings;

@end

NS_ASSUME_NONNULL_END
