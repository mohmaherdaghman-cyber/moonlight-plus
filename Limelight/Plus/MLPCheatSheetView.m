//
//  MLPCheatSheetView.m
//  Moonlight+
//

#import "MLPCheatSheetView.h"
#import "MLPSettings.h"

@implementation MLPCheatSheetView

+ (NSArray<NSArray<NSString *> *> *)rowsForAbsolute:(BOOL)absolute fingers:(NSInteger)fingers {
    NSString *kb = [NSString stringWithFormat:@"%ld-finger tap", (long)fingers];
    NSString *kbAr = [NSString stringWithFormat:@"لمسة بـ %ld صوابع", (long)fingers];
    if (absolute) {
        return @[
            @[@"Tap", @"لمسة", @"Left click", @"كليك شمال"],
            @[@"Touch and drag", @"المس واسحب", @"Drag / select", @"سحب أو تحديد"],
            @[@"Long press", @"ضغطة طويلة", @"Right click", @"كليك يمين"],
            @[@"Two-finger tap", @"لمسة بصباعين", @"Right click", @"كليك يمين"],
            @[@"Two-finger drag", @"اسحب بصباعين", @"Scroll (up/down/sideways)", @"سكرول فوق وتحت وجنب"],
            @[@"Pinch", @"قرّب صباعين أو بعّدهم", @"Zoom the picture", @"تكبير الصورة"],
            @[kb, kbAr, @"Show / hide keyboard", @"إظهار أو إخفاء الكيبورد"],
            @[@"Swipe from left edge", @"اسحب من الحافة الشمال", @"Disconnect", @"قطع الاتصال"],
        ];
    }
    return @[
        @[@"Move one finger", @"حرّك صباع", @"Move the mouse", @"تحريك الماوس"],
        @[@"Tap", @"لمسة", @"Left click", @"كليك شمال"],
        @[@"Long press, then move", @"ضغطة طويلة وبعدين حرّك", @"Drag", @"سحب"],
        @[@"Two-finger tap", @"لمسة بصباعين", @"Right click", @"كليك يمين"],
        @[@"Two-finger drag", @"اسحب بصباعين", @"Scroll (up/down/sideways)", @"سكرول فوق وتحت وجنب"],
        @[kb, kbAr, @"Show / hide keyboard", @"إظهار أو إخفاء الكيبورد"],
        @[@"Swipe from left edge", @"اسحب من الحافة الشمال", @"Disconnect", @"قطع الاتصال"],
    ];
}

+ (void)showInView:(UIView *)view absoluteTouchMode:(BOOL)absolute {
    for (UIView *v in view.subviews) {
        if ([v isKindOfClass:[MLPCheatSheetView class]]) return;
    }
    MLPCheatSheetView *sheet = [[MLPCheatSheetView alloc] initWithFrame:view.bounds];
    sheet.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    sheet.backgroundColor = [UIColor colorWithWhite:0 alpha:0.55];

    UIVisualEffectView *card = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemThickMaterialDark]];
    card.translatesAutoresizingMaskIntoConstraints = NO;
    card.layer.cornerRadius = 20;
    card.clipsToBounds = YES;
    [sheet addSubview:card];

    UIStackView *stack = [[UIStackView alloc] init];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 10;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [card.contentView addSubview:stack];

    UILabel *title = [[UILabel alloc] init];
    title.text = absolute ? @"Touchscreen mode gestures  ·  إيماءات وضع اللمس" : @"Trackpad mode gestures  ·  إيماءات وضع التاتش باد";
    title.font = [UIFont systemFontOfSize:20 weight:UIFontWeightBold];
    title.textColor = UIColor.whiteColor;
    title.numberOfLines = 0;
    title.textAlignment = NSTextAlignmentCenter;
    [stack addArrangedSubview:title];

    for (NSArray<NSString *> *row in [self rowsForAbsolute:absolute fingers:[MLPSettings shared].keyboardFingerCount]) {
        UIStackView *line = [[UIStackView alloc] init];
        line.axis = UILayoutConstraintAxisHorizontal;
        line.distribution = UIStackViewDistributionFillEqually;
        line.spacing = 16;

        UILabel *g = [[UILabel alloc] init];
        g.numberOfLines = 0;
        NSMutableAttributedString *gs = [[NSMutableAttributedString alloc] initWithString:row[0]
            attributes:@{NSFontAttributeName: [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold], NSForegroundColorAttributeName: UIColor.whiteColor}];
        [gs appendAttributedString:[[NSAttributedString alloc] initWithString:[@"\n" stringByAppendingString:row[1]]
            attributes:@{NSFontAttributeName: [UIFont systemFontOfSize:15], NSForegroundColorAttributeName: [UIColor colorWithWhite:1 alpha:0.75]}]];
        g.attributedText = gs;

        UILabel *a = [[UILabel alloc] init];
        a.numberOfLines = 0;
        NSMutableAttributedString *as = [[NSMutableAttributedString alloc] initWithString:row[2]
            attributes:@{NSFontAttributeName: [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold], NSForegroundColorAttributeName: [UIColor colorWithRed:1 green:0.82 blue:0.45 alpha:1]}];
        [as appendAttributedString:[[NSAttributedString alloc] initWithString:[@"\n" stringByAppendingString:row[3]]
            attributes:@{NSFontAttributeName: [UIFont systemFontOfSize:15], NSForegroundColorAttributeName: [UIColor colorWithWhite:1 alpha:0.75]}]];
        a.attributedText = as;

        [line addArrangedSubview:g];
        [line addArrangedSubview:a];
        [stack addArrangedSubview:line];
    }

    UILabel *foot = [[UILabel alloc] init];
    foot.text = @"Buttons on the right: ⌨︎ keyboard · ? this help · ⚙︎ settings. Tap to close.\nالزراير اللي على اليمين: الكيبورد، المساعدة دي، الإعدادات. المس أي حتة للقفل.";
    foot.font = [UIFont systemFontOfSize:13];
    foot.textColor = [UIColor colorWithWhite:1 alpha:0.7];
    foot.numberOfLines = 0;
    foot.textAlignment = NSTextAlignmentCenter;
    [stack addArrangedSubview:foot];

    [NSLayoutConstraint activateConstraints:@[
        [card.centerXAnchor constraintEqualToAnchor:sheet.centerXAnchor],
        [card.centerYAnchor constraintEqualToAnchor:sheet.centerYAnchor],
        [card.widthAnchor constraintLessThanOrEqualToConstant:640],
        [card.widthAnchor constraintLessThanOrEqualToAnchor:sheet.widthAnchor multiplier:0.92],
        [card.heightAnchor constraintLessThanOrEqualToAnchor:sheet.heightAnchor multiplier:0.92],
        [stack.leadingAnchor constraintEqualToAnchor:card.contentView.leadingAnchor constant:24],
        [stack.trailingAnchor constraintEqualToAnchor:card.contentView.trailingAnchor constant:-24],
        [stack.topAnchor constraintEqualToAnchor:card.contentView.topAnchor constant:20],
        [stack.bottomAnchor constraintEqualToAnchor:card.contentView.bottomAnchor constant:-20],
    ]];
    NSLayoutConstraint *w = [card.widthAnchor constraintEqualToConstant:640];
    w.priority = UILayoutPriorityDefaultHigh;
    w.active = YES;

    [sheet addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:sheet action:@selector(dismiss)]];
    sheet.alpha = 0;
    [view addSubview:sheet];
    [UIView animateWithDuration:0.25 animations:^{ sheet.alpha = 1; }];
    [MLPSettings shared].cheatSheetShown = YES;
}

- (void)dismiss {
    [UIView animateWithDuration:0.2 animations:^{ self.alpha = 0; } completion:^(BOOL f) { [self removeFromSuperview]; }];
}

@end
