//
//  MLPSettings.m
//  Moonlight+
//

#import "MLPSettings.h"
#import <CoreGraphics/CoreGraphics.h>

NSNotificationName const MLPSettingsDidChangeNotification = @"MLPSettingsDidChangeNotification";

static NSString *const kScrollSpeed = @"mlp.scrollSpeed";
static NSString *const kNatural = @"mlp.naturalScrolling";
static NSString *const kMomentum = @"mlp.scrollMomentum";
static NSString *const kAutocorrect = @"mlp.autocorrect";
static NSString *const kAutocap = @"mlp.autocapitalize";
static NSString *const kFingers = @"mlp.keyboardFingerCount";
static NSString *const kChips = @"mlp.shortcutChips";
static NSString *const kCheatSheet = @"mlp.cheatSheetShown";
static NSString *const kOverlayX = @"mlp.overlayX";
static NSString *const kOverlayY = @"mlp.overlayY";

@implementation MLPSettings {
    NSUserDefaults *_d;
}

+ (instancetype)shared {
    static MLPSettings *s;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ s = [[MLPSettings alloc] init]; });
    return s;
}

+ (NSArray<NSString *> *)defaultShortcutChips {
    return @[@"Copy=Ctrl+C", @"Paste=Ctrl+V", @"Cut=Ctrl+X", @"Undo=Ctrl+Z", @"Select all=Ctrl+A",
             @"Alt+Tab=Alt+Tab", @"Start=Win", @"Desktop=Win+D", @"Task View=Win+Tab",
             @"Close=Alt+F4", @"Task Manager=Ctrl+Shift+Esc", @"PrtSc=PrtSc", @"Language=Win+Space"];
}

- (instancetype)init {
    if ((self = [super init])) {
        _d = [NSUserDefaults standardUserDefaults];
        [_d registerDefaults:@{
            kScrollSpeed: @(1.0f),
            kNatural: @YES,
            kMomentum: @YES,
            kAutocorrect: @YES,
            kAutocap: @NO,
            kFingers: @3,
            kChips: [MLPSettings defaultShortcutChips],
            kCheatSheet: @NO,
            kOverlayX: @(0.97),
            kOverlayY: @(0.12),
        }];
    }
    return self;
}

- (float)scrollSpeed { return MAX(0.25f, MIN(4.0f, [_d floatForKey:kScrollSpeed])); }
- (void)setScrollSpeed:(float)v { [_d setFloat:v forKey:kScrollSpeed]; }
- (BOOL)naturalScrolling { return [_d boolForKey:kNatural]; }
- (void)setNaturalScrolling:(BOOL)v { [_d setBool:v forKey:kNatural]; }
- (BOOL)scrollMomentum { return [_d boolForKey:kMomentum]; }
- (void)setScrollMomentum:(BOOL)v { [_d setBool:v forKey:kMomentum]; }
- (BOOL)autocorrect { return [_d boolForKey:kAutocorrect]; }
- (void)setAutocorrect:(BOOL)v { [_d setBool:v forKey:kAutocorrect]; }
- (BOOL)autocapitalize { return [_d boolForKey:kAutocap]; }
- (void)setAutocapitalize:(BOOL)v { [_d setBool:v forKey:kAutocap]; }
- (NSInteger)keyboardFingerCount { return MAX(3, MIN(5, [_d integerForKey:kFingers])); }
- (void)setKeyboardFingerCount:(NSInteger)v { [_d setInteger:v forKey:kFingers]; }
- (NSArray<NSString *> *)shortcutChips {
    NSArray *a = [_d arrayForKey:kChips];
    return a ?: [MLPSettings defaultShortcutChips];
}
- (void)setShortcutChips:(NSArray<NSString *> *)v { [_d setObject:v forKey:kChips]; }
- (BOOL)cheatSheetShown { return [_d boolForKey:kCheatSheet]; }
- (void)setCheatSheetShown:(BOOL)v { [_d setBool:v forKey:kCheatSheet]; }
- (CGPoint)overlayPosition { return CGPointMake([_d doubleForKey:kOverlayX], [_d doubleForKey:kOverlayY]); }
- (void)setOverlayPosition:(CGPoint)p { [_d setDouble:p.x forKey:kOverlayX]; [_d setDouble:p.y forKey:kOverlayY]; }

- (void)notifyChanged {
    [[NSNotificationCenter defaultCenter] postNotificationName:MLPSettingsDidChangeNotification object:self];
}

@end
