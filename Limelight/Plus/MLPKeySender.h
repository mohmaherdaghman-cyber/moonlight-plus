//
//  MLPKeySender.h
//  Moonlight+
//
//  Ordered delivery of text and key events to the host, plus the sticky
//  modifier state used by the soft keyboard and its accessory bar.
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_OPTIONS(uint8_t, MLPModifiers) {
    MLPModNone  = 0,
    MLPModShift = 1 << 0,
    MLPModCtrl  = 1 << 1,
    MLPModAlt   = 1 << 2,
    MLPModWin   = 1 << 3,
};

// Windows virtual-key codes we use
enum {
    MLP_VK_BACK = 0x08, MLP_VK_TAB = 0x09, MLP_VK_RETURN = 0x0D, MLP_VK_ESCAPE = 0x1B,
    MLP_VK_SPACE = 0x20, MLP_VK_PRIOR = 0x21, MLP_VK_NEXT = 0x22, MLP_VK_END = 0x23, MLP_VK_HOME = 0x24,
    MLP_VK_LEFT = 0x25, MLP_VK_UP = 0x26, MLP_VK_RIGHT = 0x27, MLP_VK_DOWN = 0x28,
    MLP_VK_SNAPSHOT = 0x2C, MLP_VK_INSERT = 0x2D, MLP_VK_DELETE = 0x2E,
    MLP_VK_LWIN = 0x5B, MLP_VK_F1 = 0x70,
    MLP_VK_LSHIFT = 0xA0, MLP_VK_LCONTROL = 0xA2, MLP_VK_LMENU = 0xA4,
};

typedef NS_ENUM(NSInteger, MLPStickyState) {
    MLPStickyOff = 0,
    MLPStickyOnce,
    MLPStickyLocked,
};

extern NSNotificationName const MLPModifiersDidChangeNotification;

@interface MLPKeySender : NSObject

// Text in any language (Arabic, English, emoji...) as UTF-8 text events.
// Independent of the Windows keyboard layout.
+ (void)sendText:(NSString *)text;

// Tap one key with modifiers held around it.
+ (void)tapKey:(short)vk modifiers:(MLPModifiers)mods;
+ (void)tapKey:(short)vk repeat:(NSInteger)count;

// Press keys in order, then release in reverse (e.g. Ctrl, Shift, Esc).
+ (void)sendCombo:(NSArray<NSNumber *> *)vks;

// "Ctrl+Shift+Esc" -> @[0xA2, 0xA0, 0x1B]. nil if anything is unknown.
+ (nullable NSArray<NSNumber *> *)parseCombo:(NSString *)combo;

// Sticky modifiers (soft keyboard bar). Tap = once, double-tap = lock.
+ (MLPStickyState)stickyStateFor:(MLPModifiers)mod;
+ (void)tapSticky:(MLPModifiers)mod;
+ (MLPModifiers)activeStickyModifiers;
+ (void)consumeOnceModifiers;
+ (void)clearStickyModifiers;

@end

NS_ASSUME_NONNULL_END
