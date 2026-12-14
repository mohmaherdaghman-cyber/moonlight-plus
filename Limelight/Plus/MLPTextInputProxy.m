//
//  MLPTextInputProxy.m
//  Moonlight+
//

#import "MLPTextInputProxy.h"
#import "MLPKeySender.h"
#import "MLPSettings.h"
#import "MLPKeyboardAccessoryBar.h"
#import "KeyboardSupport.h"

// Keep the local buffer short; old text is no longer useful for autocorrect.
static const NSUInteger kMaxBuffer = 120;

@implementation MLPTextInputProxy {
    NSString *_sent;          // what the PC has received since the last reset
    BOOL _suppress;           // ignore delegate callbacks we caused ourselves
    MLPKeyboardAccessoryBar *_bar;
}

- (instancetype)init {
    if ((self = [super initWithFrame:CGRectMake(0, 0, 1, 1) textContainer:nil])) {
        _sent = @"";
        self.delegate = self;
        self.alpha = 0.02;                       // must stay in the hierarchy and "visible"
        self.backgroundColor = UIColor.clearColor;
        self.textColor = UIColor.clearColor;
        self.tintColor = UIColor.clearColor;
        self.scrollEnabled = NO;
        self.editable = YES;
        self.selectable = YES;
        self.keyboardType = UIKeyboardTypeDefault;
        self.keyboardAppearance = UIKeyboardAppearanceDark;
        self.returnKeyType = UIReturnKeyDefault;
        self.smartQuotesType = UITextSmartQuotesTypeNo;
        self.smartDashesType = UITextSmartDashesTypeNo;
        self.smartInsertDeleteType = UITextSmartInsertDeleteTypeNo;
        self.spellCheckingType = UITextSpellCheckingTypeNo;
        if (@available(iOS 17.0, *)) {
            self.inlinePredictionType = UITextInlinePredictionTypeNo;
        }
        self.accessibilityElementsHidden = YES;

        _bar = [[MLPKeyboardAccessoryBar alloc] initWithProxy:self];
        self.inputAccessoryView = _bar;

        [self applySettings];
    }
    return self;
}

- (void)applySettings {
    MLPSettings *s = [MLPSettings shared];
    self.autocorrectionType = s.autocorrect ? UITextAutocorrectionTypeYes : UITextAutocorrectionTypeNo;
    self.autocapitalizationType = s.autocapitalize ? UITextAutocapitalizationTypeSentences : UITextAutocapitalizationTypeNone;
    [_bar reloadChips];
    if (self.isFirstResponder) {
        [self reloadInputViews];
    }
}

- (BOOL)keyboardVisible { return self.isFirstResponder; }

- (void)showKeyboard {
    if (!self.isFirstResponder) {
        [self resetBuffer];
        [self applySettings];
        [self becomeFirstResponder];
    }
}

- (void)hideKeyboard {
    if (self.isFirstResponder) {
        [self resignFirstResponder];
    }
    [MLPKeySender clearStickyModifiers];
}

- (void)toggleKeyboard {
    if (self.isFirstResponder) [self hideKeyboard]; else [self showKeyboard];
}

- (BOOL)canBecomeFirstResponder { return YES; }

// Never steal touches from the stream.
- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event { return NO; }

// No copy/paste/undo menus on the invisible view.
- (UIEditingInteractionConfiguration)editingInteractionConfiguration {
    return UIEditingInteractionConfigurationNone;
}

#pragma mark Buffer

- (void)resetBuffer {
    _suppress = YES;
    self.text = @"";
    _sent = @"";
    _suppress = NO;
}

// Number of user-perceived characters (Backspace deletes one of these).
static NSUInteger MLPCharCount(NSString *s) {
    __block NSUInteger n = 0;
    [s enumerateSubstringsInRange:NSMakeRange(0, s.length)
                          options:NSStringEnumerationByComposedCharacterSequences
                       usingBlock:^(NSString *sub, NSRange r, NSRange er, BOOL *stop) { n++; }];
    return n;
}

// Length (UTF-16) of the common prefix, snapped back to a character boundary.
static NSUInteger MLPCommonPrefix(NSString *a, NSString *b) {
    NSUInteger n = MIN(a.length, b.length), i = 0;
    while (i < n && [a characterAtIndex:i] == [b characterAtIndex:i]) i++;
    if (i < a.length && i > 0) i = [a rangeOfComposedCharacterSequenceAtIndex:i].location;
    if (i < b.length && i > 0) i = MIN(i, [b rangeOfComposedCharacterSequenceAtIndex:i].location);
    return i;
}

- (void)syncToHost {
    if (_suppress) return;
    // While the IME is composing (marked text), wait for the committed result.
    if (self.markedTextRange != nil) return;

    NSString *now = self.text ?: @"";
    if ([now isEqualToString:_sent]) return;

    NSUInteger p = MLPCommonPrefix(_sent, now);
    NSString *removed = [_sent substringFromIndex:p];
    NSString *added = [now substringFromIndex:p];

    NSUInteger backspaces = MLPCharCount(removed);
    if (backspaces > 0) {
        [MLPKeySender tapKey:MLP_VK_BACK repeat:(NSInteger)backspaces];
    }
    if (added.length > 0) {
        [self sendTyped:added];
    }
    _sent = now;

    if (now.length > kMaxBuffer) {
        [self resetBuffer];
    }
}

// Typed text: with an active sticky modifier a single Latin key becomes a
// shortcut (Ctrl+C...). Otherwise it is sent as text.
- (void)sendTyped:(NSString *)added {
    MLPModifiers mods = [MLPKeySender activeStickyModifiers];
    if (mods != 0 && added.length == 1) {
        struct KeyEvent ev = [KeyboardSupport translateKeyEvent:[added characterAtIndex:0] withModifierFlags:0];
        if (ev.keycode != 0) {
            if (ev.modifier & 0x01) mods |= MLPModShift;
            [MLPKeySender tapKey:(short)ev.keycode modifiers:mods];
            [MLPKeySender consumeOnceModifiers];
            return;
        }
    }
    [MLPKeySender sendText:added];
    [MLPKeySender consumeOnceModifiers];
}

#pragma mark UITextViewDelegate

- (BOOL)textView:(UITextView *)textView shouldChangeTextInRange:(NSRange)range replacementText:(NSString *)text {
    if ([text isEqualToString:@"\n"]) {
        [self syncToHost];
        [MLPKeySender tapKey:MLP_VK_RETURN modifiers:[MLPKeySender activeStickyModifiers]];
        [MLPKeySender consumeOnceModifiers];
        [self resetBuffer];
        return NO;
    }
    if ([text isEqualToString:@"\t"]) {
        [self syncToHost];
        [MLPKeySender tapKey:MLP_VK_TAB modifiers:[MLPKeySender activeStickyModifiers]];
        [MLPKeySender consumeOnceModifiers];
        return NO;
    }
    return YES;
}

- (void)textViewDidChange:(UITextView *)textView {
    [self syncToHost];
}

// Keep the caret at the end. If the user moves it with the keyboard's
// trackpad (long-press on space), send arrow keys to the PC instead.
- (void)textViewDidChangeSelection:(UITextView *)textView {
    if (_suppress || self.markedTextRange != nil) return;
    NSRange sel = self.selectedRange;
    NSUInteger end = self.text.length;
    if (sel.length == 0 && sel.location < end && [self.text isEqualToString:_sent]) {
        NSString *after = [self.text substringFromIndex:sel.location];
        NSUInteger steps = MLPCharCount(after);
        [MLPKeySender tapKey:MLP_VK_LEFT repeat:(NSInteger)steps];
        [self resetBuffer];
    }
}

#pragma mark Backspace on an empty buffer

- (void)deleteBackward {
    if (self.text.length == 0 && self.markedTextRange == nil) {
        // Nothing local to delete: the keyboard still means "Backspace".
        [MLPKeySender tapKey:MLP_VK_BACK modifiers:[MLPKeySender activeStickyModifiers]];
        [MLPKeySender consumeOnceModifiers];
        return;
    }
    [super deleteBackward];
}

#pragma mark Hardware keyboard

// With a hardware keyboard, keys go to the PC as real key events (like upstream),
// not through the text buffer.
- (void)pressesBegan:(NSSet<UIPress *> *)presses withEvent:(UIPressesEvent *)event {
    BOOL handled = NO;
    for (UIPress *press in presses) {
        if ([KeyboardSupport sendKeyEventForPress:press down:YES]) handled = YES;
    }
    if (!handled) [super pressesBegan:presses withEvent:event];
}

- (void)pressesEnded:(NSSet<UIPress *> *)presses withEvent:(UIPressesEvent *)event {
    BOOL handled = NO;
    for (UIPress *press in presses) {
        if ([KeyboardSupport sendKeyEventForPress:press down:NO]) handled = YES;
    }
    if (!handled) [super pressesEnded:presses withEvent:event];
}

- (void)pressesCancelled:(NSSet<UIPress *> *)presses withEvent:(UIPressesEvent *)event {
    for (UIPress *press in presses) {
        [KeyboardSupport sendKeyEventForPress:press down:NO];
    }
    [super pressesCancelled:presses withEvent:event];
}

@end
