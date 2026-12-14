//
//  MLPKeyboardAccessoryBar.m
//  Moonlight+
//

#import "MLPKeyboardAccessoryBar.h"
#import "MLPTextInputProxy.h"
#import "MLPKeySender.h"
#import "MLPSettings.h"

static const CGFloat kBarHeight = 52;

@implementation MLPKeyboardAccessoryBar {
    __weak MLPTextInputProxy *_proxy;
    UIScrollView *_scroll;
    UIStackView *_stack;
    NSMutableDictionary<NSNumber *, UIButton *> *_modButtons;
}

- (instancetype)initWithProxy:(MLPTextInputProxy *)proxy {
    if ((self = [super initWithFrame:CGRectMake(0, 0, 100, kBarHeight) inputViewStyle:UIInputViewStyleKeyboard])) {
        _proxy = proxy;
        _modButtons = [NSMutableDictionary dictionary];
        self.allowsSelfSizing = YES;
        self.translatesAutoresizingMaskIntoConstraints = NO;

        _scroll = [[UIScrollView alloc] init];
        _scroll.translatesAutoresizingMaskIntoConstraints = NO;
        _scroll.showsHorizontalScrollIndicator = NO;
        _scroll.alwaysBounceHorizontal = YES;
        _scroll.delaysContentTouches = NO;
        [self addSubview:_scroll];

        _stack = [[UIStackView alloc] init];
        _stack.translatesAutoresizingMaskIntoConstraints = NO;
        _stack.axis = UILayoutConstraintAxisHorizontal;
        _stack.spacing = 6;
        _stack.alignment = UIStackViewAlignmentCenter;
        [_scroll addSubview:_stack];

        [NSLayoutConstraint activateConstraints:@[
            [self.heightAnchor constraintEqualToConstant:kBarHeight],
            [_scroll.leadingAnchor constraintEqualToAnchor:self.safeAreaLayoutGuide.leadingAnchor],
            [_scroll.trailingAnchor constraintEqualToAnchor:self.safeAreaLayoutGuide.trailingAnchor],
            [_scroll.topAnchor constraintEqualToAnchor:self.topAnchor],
            [_scroll.bottomAnchor constraintEqualToAnchor:self.bottomAnchor],
            [_stack.leadingAnchor constraintEqualToAnchor:_scroll.contentLayoutGuide.leadingAnchor constant:8],
            [_stack.trailingAnchor constraintEqualToAnchor:_scroll.contentLayoutGuide.trailingAnchor constant:-8],
            [_stack.topAnchor constraintEqualToAnchor:_scroll.contentLayoutGuide.topAnchor],
            [_stack.bottomAnchor constraintEqualToAnchor:_scroll.contentLayoutGuide.bottomAnchor],
            [_stack.heightAnchor constraintEqualToAnchor:_scroll.frameLayoutGuide.heightAnchor],
        ]];

        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(updateModifierButtons)
                                                     name:MLPModifiersDidChangeNotification object:nil];
        [self rebuild];
    }
    return self;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (CGSize)intrinsicContentSize {
    return CGSizeMake(UIViewNoIntrinsicMetric, kBarHeight);
}

#pragma mark Building

- (UIButton *)buttonWithTitle:(NSString *)title handler:(void (^)(void))handler {
    UIButtonConfiguration *cfg = [UIButtonConfiguration grayButtonConfiguration];
    cfg.title = title;
    cfg.cornerStyle = UIButtonConfigurationCornerStyleMedium;
    cfg.contentInsets = NSDirectionalEdgeInsetsMake(8, 12, 8, 12);
    cfg.titleTextAttributesTransformer = ^NSDictionary<NSAttributedStringKey, id> *(NSDictionary<NSAttributedStringKey, id> *attrs) {
        NSMutableDictionary *m = [attrs mutableCopy];
        m[NSFontAttributeName] = [UIFont systemFontOfSize:16 weight:UIFontWeightMedium];
        return m;
    };
    UIButton *b = [UIButton buttonWithConfiguration:cfg primaryAction:[UIAction actionWithHandler:^(UIAction *a) {
        UIImpactFeedbackGenerator *g = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
        [g impactOccurred];
        handler();
    }]];
    [b.heightAnchor constraintEqualToConstant:38].active = YES;
    [b.widthAnchor constraintGreaterThanOrEqualToConstant:44].active = YES;
    return b;
}

- (UIView *)separator {
    UIView *v = [[UIView alloc] init];
    v.backgroundColor = [UIColor.separatorColor colorWithAlphaComponent:0.6];
    [v.widthAnchor constraintEqualToConstant:1].active = YES;
    [v.heightAnchor constraintEqualToConstant:26].active = YES;
    return v;
}

- (void)addKey:(NSString *)title vk:(short)vk {
    [_stack addArrangedSubview:[self buttonWithTitle:title handler:^{
        [MLPKeySender tapKey:vk modifiers:[MLPKeySender activeStickyModifiers]];
        [MLPKeySender consumeOnceModifiers];
    }]];
}

- (void)rebuild {
    for (UIView *v in _stack.arrangedSubviews) {
        [_stack removeArrangedSubview:v];
        [v removeFromSuperview];
    }
    [_modButtons removeAllObjects];

    __weak typeof(self) weakSelf = self;
    UIButton *hide = [self buttonWithTitle:@"⌄" handler:^{
        [[weakSelf proxyRef] hideKeyboard];
    }];
    hide.accessibilityLabel = @"Hide keyboard";
    [_stack addArrangedSubview:hide];
    [_stack addArrangedSubview:[self separator]];

    NSArray *mods = @[@[@"Ctrl", @(MLPModCtrl)], @[@"Alt", @(MLPModAlt)], @[@"Shift", @(MLPModShift)], @[@"Win", @(MLPModWin)]];
    for (NSArray *m in mods) {
        MLPModifiers mod = (MLPModifiers)[m[1] unsignedCharValue];
        UIButton *b = [self buttonWithTitle:m[0] handler:^{
            [MLPKeySender tapSticky:mod];
        }];
        _modButtons[m[1]] = b;
        [_stack addArrangedSubview:b];
    }
    [_stack addArrangedSubview:[self separator]];

    [self addKey:@"Esc" vk:MLP_VK_ESCAPE];
    [self addKey:@"Tab" vk:MLP_VK_TAB];
    [self addKey:@"←" vk:MLP_VK_LEFT];
    [self addKey:@"↑" vk:MLP_VK_UP];
    [self addKey:@"↓" vk:MLP_VK_DOWN];
    [self addKey:@"→" vk:MLP_VK_RIGHT];
    [self addKey:@"Del" vk:MLP_VK_DELETE];
    [self addKey:@"Home" vk:MLP_VK_HOME];
    [self addKey:@"End" vk:MLP_VK_END];
    [self addKey:@"PgUp" vk:MLP_VK_PRIOR];
    [self addKey:@"PgDn" vk:MLP_VK_NEXT];
    [_stack addArrangedSubview:[self separator]];

    for (int i = 1; i <= 12; i++) {
        [self addKey:[NSString stringWithFormat:@"F%d", i] vk:(short)(MLP_VK_F1 + i - 1)];
    }
    [_stack addArrangedSubview:[self separator]];

    NSArray<NSString *> *chips = [MLPSettings shared].shortcutChips;
    [chips enumerateObjectsUsingBlock:^(NSString *chip, NSUInteger idx, BOOL *stop) {
        NSString *name = chip, *combo = chip;
        NSRange eq = [chip rangeOfString:@"="];
        if (eq.location != NSNotFound) {
            name = [chip substringToIndex:eq.location];
            combo = [chip substringFromIndex:eq.location + 1];
        }
        NSArray *vks = [MLPKeySender parseCombo:combo];
        if (vks == nil) return;
        UIButton *b = [self buttonWithTitle:name handler:^{
            [MLPKeySender sendCombo:vks];
            [MLPKeySender consumeOnceModifiers];
        }];
        UIButtonConfiguration *cfg = b.configuration;
        cfg.baseBackgroundColor = [UIColor colorWithRed:0.56 green:0.24 blue:0.86 alpha:0.35];
        b.configuration = cfg;
        b.tag = (NSInteger)idx;
        [b addGestureRecognizer:[[UILongPressGestureRecognizer alloc] initWithTarget:weakSelf action:@selector(chipLongPressed:)]];
        [self->_stack addArrangedSubview:b];
    }];

    UIButton *add = [self buttonWithTitle:@"＋" handler:^{
        [weakSelf editChipAtIndex:-1];
    }];
    add.accessibilityLabel = @"Add shortcut";
    [_stack addArrangedSubview:add];

    [self updateModifierButtons];
}

- (MLPTextInputProxy *)proxyRef { return _proxy; }

- (void)reloadChips {
    [self rebuild];
}

- (void)updateModifierButtons {
    [_modButtons enumerateKeysAndObjectsUsingBlock:^(NSNumber *key, UIButton *b, BOOL *stop) {
        MLPStickyState st = [MLPKeySender stickyStateFor:(MLPModifiers)key.unsignedCharValue];
        UIButtonConfiguration *cfg = b.configuration;
        switch (st) {
            case MLPStickyOff:
                cfg.baseBackgroundColor = nil;
                cfg.baseForegroundColor = nil;
                cfg.subtitle = nil;
                break;
            case MLPStickyOnce:
                cfg.baseBackgroundColor = UIColor.systemBlueColor;
                cfg.baseForegroundColor = UIColor.whiteColor;
                cfg.subtitle = nil;
                break;
            case MLPStickyLocked:
                cfg.baseBackgroundColor = UIColor.systemOrangeColor;
                cfg.baseForegroundColor = UIColor.whiteColor;
                cfg.subtitle = @"🔒";
                break;
        }
        b.configuration = cfg;
    }];
}

#pragma mark Chip editing

- (UIViewController *)presenter {
    UIViewController *vc = _proxy.window.rootViewController;
    while (vc.presentedViewController != nil && !vc.presentedViewController.isBeingDismissed) {
        vc = vc.presentedViewController;
    }
    return vc;
}

- (void)chipLongPressed:(UILongPressGestureRecognizer *)g {
    if (g.state != UIGestureRecognizerStateBegan) return;
    NSInteger idx = g.view.tag;
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:nil message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    __weak typeof(self) weakSelf = self;
    [sheet addAction:[UIAlertAction actionWithTitle:@"Edit / تعديل" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [weakSelf editChipAtIndex:idx];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"Delete / حذف" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        NSMutableArray *chips = [[MLPSettings shared].shortcutChips mutableCopy];
        if (idx >= 0 && idx < (NSInteger)chips.count) [chips removeObjectAtIndex:(NSUInteger)idx];
        [MLPSettings shared].shortcutChips = chips;
        [weakSelf rebuild];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"Reset all / رجوع للأصل" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [MLPSettings shared].shortcutChips = [MLPSettings defaultShortcutChips];
        [weakSelf rebuild];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"Cancel / إلغاء" style:UIAlertActionStyleCancel handler:nil]];
    UIViewController *p = [self presenter];
    sheet.popoverPresentationController.sourceView = p.view;
    CGRect r = [g.view convertRect:g.view.bounds toView:nil];
    sheet.popoverPresentationController.sourceRect = [p.view convertRect:r fromView:nil];
    [p presentViewController:sheet animated:YES completion:nil];
}

// idx < 0 adds a new chip
- (void)editChipAtIndex:(NSInteger)idx {
    NSArray<NSString *> *chips = [MLPSettings shared].shortcutChips;
    NSString *name = @"", *combo = @"";
    if (idx >= 0 && idx < (NSInteger)chips.count) {
        NSString *chip = chips[(NSUInteger)idx];
        NSRange eq = [chip rangeOfString:@"="];
        if (eq.location != NSNotFound) {
            name = [chip substringToIndex:eq.location];
            combo = [chip substringFromIndex:eq.location + 1];
        }
    }
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Shortcut / اختصار"
                                                                   message:@"Keys joined with +, e.g. Ctrl+Shift+T, Win+E, Alt+F4"
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.placeholder = @"Name / الاسم";
        tf.text = name;
    }];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.placeholder = @"Ctrl+Shift+T";
        tf.text = combo;
        tf.autocorrectionType = UITextAutocorrectionTypeNo;
        tf.autocapitalizationType = UITextAutocapitalizationTypeWords;
    }];
    __weak typeof(self) weakSelf = self;
    __weak UIAlertController *weakAlert = alert;
    [alert addAction:[UIAlertAction actionWithTitle:@"Cancel / إلغاء" style:UIAlertActionStyleCancel handler:^(UIAlertAction *a) {
        [[weakSelf proxyRef] showKeyboard];
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Save / حفظ" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        NSString *n = [weakAlert.textFields[0].text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
        NSString *c = [weakAlert.textFields[1].text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
        if (n.length == 0) n = c;
        if ([MLPKeySender parseCombo:c] != nil) {
            NSMutableArray *list = [[MLPSettings shared].shortcutChips mutableCopy];
            NSString *entry = [NSString stringWithFormat:@"%@=%@", [n stringByReplacingOccurrencesOfString:@"=" withString:@" "], c];
            if (idx >= 0 && idx < (NSInteger)list.count) list[(NSUInteger)idx] = entry; else [list addObject:entry];
            [MLPSettings shared].shortcutChips = list;
            [weakSelf rebuild];
        }
        [[weakSelf proxyRef] showKeyboard];
    }]];
    [[self presenter] presentViewController:alert animated:YES completion:nil];
}

@end
