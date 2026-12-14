//
//  MLPSettingsViewController.m
//  Moonlight+
//

#import "MLPSettingsViewController.h"
#import "MLPSettings.h"

typedef NS_ENUM(NSInteger, MLPSection) {
    MLPSectionScroll = 0,
    MLPSectionKeyboard,
    MLPSectionCount,
};

@implementation MLPSettingsViewController

+ (void)presentFrom:(UIViewController *)presenter {
    MLPSettingsViewController *vc = [[MLPSettingsViewController alloc] initWithStyle:UITableViewStyleInsetGrouped];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:vc];
    nav.modalPresentationStyle = UIModalPresentationFormSheet;
    nav.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    [presenter presentViewController:nav animated:YES completion:nil];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Moonlight+";
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone
                                                                                           target:self action:@selector(done)];
}

- (void)done {
    [[MLPSettings shared] notifyChanged];
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [[MLPSettings shared] notifyChanged];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return MLPSectionCount; }

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    switch (section) {
        case MLPSectionScroll: return @"Scrolling · السكرول";
        case MLPSectionKeyboard: return @"Keyboard · الكيبورد";
    }
    return nil;
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    switch (section) {
        case MLPSectionScroll: return @"Two-finger drag scrolls the PC in every touch mode. · السحب بصباعين بيعمل سكرول في كل الأوضاع.";
        case MLPSectionKeyboard: return @"Text is sent as real characters, so Arabic and English work whatever language Windows is set to. · الكلام بيتبعت حروف حقيقية، فالعربي والإنجليزي شغالين مهما كانت لغة ويندوز.";
    }
    return nil;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    switch (section) {
        case MLPSectionScroll: return 3;
        case MLPSectionKeyboard: return 3;
    }
    return 0;
}

- (UITableViewCell *)cellWithTitle:(NSString *)title accessory:(UIView *)accessory {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    UIListContentConfiguration *c = [cell defaultContentConfiguration];
    c.text = title;
    c.textProperties.numberOfLines = 0;
    cell.contentConfiguration = c;
    cell.accessoryView = accessory;
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    return cell;
}

- (UISwitch *)switchOn:(BOOL)on action:(SEL)action {
    UISwitch *s = [[UISwitch alloc] init];
    s.on = on;
    [s addTarget:self action:action forControlEvents:UIControlEventValueChanged];
    return s;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)ip {
    MLPSettings *s = [MLPSettings shared];
    if (ip.section == MLPSectionScroll) {
        if (ip.row == 0) {
            UISlider *slider = [[UISlider alloc] initWithFrame:CGRectMake(0, 0, 220, 30)];
            slider.minimumValue = 0.25;
            slider.maximumValue = 4.0;
            slider.value = s.scrollSpeed;
            [slider addTarget:self action:@selector(speedChanged:) forControlEvents:UIControlEventValueChanged];
            return [self cellWithTitle:@"Speed · السرعة" accessory:slider];
        }
        if (ip.row == 1) {
            return [self cellWithTitle:@"Natural direction (content follows fingers) · الاتجاه الطبيعي"
                             accessory:[self switchOn:s.naturalScrolling action:@selector(naturalChanged:)]];
        }
        return [self cellWithTitle:@"Momentum (keeps gliding) · يكمّل يتزحلق بعد ما تشيل صوابعك"
                         accessory:[self switchOn:s.scrollMomentum action:@selector(momentumChanged:)]];
    }

    if (ip.row == 0) {
        return [self cellWithTitle:@"Autocorrect & suggestions · التصحيح والاقتراحات"
                         accessory:[self switchOn:s.autocorrect action:@selector(autocorrectChanged:)]];
    }
    if (ip.row == 1) {
        return [self cellWithTitle:@"Auto-capitalize · حروف كابيتال تلقائي"
                         accessory:[self switchOn:s.autocapitalize action:@selector(autocapChanged:)]];
    }
    UISegmentedControl *seg = [[UISegmentedControl alloc] initWithItems:@[@"3", @"4", @"5"]];
    seg.selectedSegmentIndex = s.keyboardFingerCount - 3;
    [seg addTarget:self action:@selector(fingersChanged:) forControlEvents:UIControlEventValueChanged];
    return [self cellWithTitle:@"Fingers to tap for keyboard · عدد الصوابع لفتح الكيبورد" accessory:seg];
}

- (void)speedChanged:(UISlider *)sl { [MLPSettings shared].scrollSpeed = sl.value; }
- (void)naturalChanged:(UISwitch *)sw { [MLPSettings shared].naturalScrolling = sw.on; }
- (void)momentumChanged:(UISwitch *)sw { [MLPSettings shared].scrollMomentum = sw.on; }
- (void)autocorrectChanged:(UISwitch *)sw { [MLPSettings shared].autocorrect = sw.on; }
- (void)autocapChanged:(UISwitch *)sw { [MLPSettings shared].autocapitalize = sw.on; }
- (void)fingersChanged:(UISegmentedControl *)seg { [MLPSettings shared].keyboardFingerCount = seg.selectedSegmentIndex + 3; }

@end
