//
//  MLPKeySender.m
//  Moonlight+
//

#import "MLPKeySender.h"
#include <Limelight.h>
#include <unistd.h>

NSNotificationName const MLPModifiersDidChangeNotification = @"MLPModifiersDidChangeNotification";

// moonlight-common-c packs a UTF-8 text event into a buffer of this size on
// the host side, so we send long strings in chunks that end on character
// boundaries.
#define MLP_UTF8_CHUNK 32

static dispatch_queue_t MLPInputQueue(void) {
    static dispatch_queue_t q;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        dispatch_queue_attr_t attr = dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_USER_INTERACTIVE, 0);
        q = dispatch_queue_create("moonlightplus.input", attr);
    });
    return q;
}

static char MLPModifierFlags(MLPModifiers m) {
    char f = 0;
    if (m & MLPModShift) f |= MODIFIER_SHIFT;
    if (m & MLPModCtrl)  f |= MODIFIER_CTRL;
    if (m & MLPModAlt)   f |= MODIFIER_ALT;
    if (m & MLPModWin)   f |= MODIFIER_META;
    return f;
}

static short MLPModifierVK(MLPModifiers m) {
    switch (m) {
        case MLPModShift: return MLP_VK_LSHIFT;
        case MLPModCtrl:  return MLP_VK_LCONTROL;
        case MLPModAlt:   return MLP_VK_LMENU;
        case MLPModWin:   return MLP_VK_LWIN;
        default:          return 0;
    }
}

static const MLPModifiers kAllMods[] = { MLPModCtrl, MLPModAlt, MLPModShift, MLPModWin };

// Track what is held so modifier flags are correct on every event.
static void MLPKeyDown(short vk, char flags) {
    LiSendKeyboardEvent((short)(0x8000 | vk), KEY_ACTION_DOWN, flags);
}
static void MLPKeyUp(short vk, char flags) {
    LiSendKeyboardEvent((short)(0x8000 | vk), KEY_ACTION_UP, flags);
}

@implementation MLPKeySender

static MLPStickyState sSticky[4];
static NSTimeInterval sLastTap[4];

static int MLPModIndex(MLPModifiers m) {
    switch (m) {
        case MLPModCtrl: return 0;
        case MLPModAlt: return 1;
        case MLPModShift: return 2;
        case MLPModWin: return 3;
        default: return -1;
    }
}

#pragma mark Text

+ (void)sendText:(NSString *)text {
    if (text.length == 0) return;
    NSString *copy = [text copy];
    dispatch_async(MLPInputQueue(), ^{
        __block NSMutableData *chunk = [NSMutableData data];
        void (^flush)(void) = ^{
            if (chunk.length > 0) {
                LiSendUtf8TextEvent(chunk.bytes, (unsigned int)chunk.length);
                chunk = [NSMutableData data];
            }
        };
        [copy enumerateSubstringsInRange:NSMakeRange(0, copy.length)
                                 options:NSStringEnumerationByComposedCharacterSequences
                              usingBlock:^(NSString *ch, NSRange r, NSRange er, BOOL *stop) {
            NSData *bytes = [ch dataUsingEncoding:NSUTF8StringEncoding];
            if (chunk.length + bytes.length > MLP_UTF8_CHUNK) {
                flush();
            }
            if (bytes.length > MLP_UTF8_CHUNK) {
                // A single huge grapheme (complex emoji); send it on its own.
                LiSendUtf8TextEvent(bytes.bytes, (unsigned int)bytes.length);
            } else {
                [chunk appendData:bytes];
            }
        }];
        flush();
    });
}

#pragma mark Keys

+ (void)tapKey:(short)vk modifiers:(MLPModifiers)mods {
    dispatch_async(MLPInputQueue(), ^{
        char flags = 0;
        for (int i = 0; i < 4; i++) {
            if (mods & kAllMods[i]) {
                flags |= MLPModifierFlags(kAllMods[i]);
                MLPKeyDown(MLPModifierVK(kAllMods[i]), flags);
            }
        }
        MLPKeyDown(vk, flags);
        usleep(10 * 1000);
        MLPKeyUp(vk, flags);
        for (int i = 3; i >= 0; i--) {
            if (mods & kAllMods[i]) {
                flags &= ~MLPModifierFlags(kAllMods[i]);
                MLPKeyUp(MLPModifierVK(kAllMods[i]), flags);
            }
        }
    });
}

+ (void)tapKey:(short)vk repeat:(NSInteger)count {
    if (count <= 0) return;
    dispatch_async(MLPInputQueue(), ^{
        for (NSInteger i = 0; i < count; i++) {
            MLPKeyDown(vk, 0);
            usleep(3 * 1000);
            MLPKeyUp(vk, 0);
        }
    });
}

+ (void)sendCombo:(NSArray<NSNumber *> *)vks {
    if (vks.count == 0) return;
    NSArray *keys = [vks copy];
    dispatch_async(MLPInputQueue(), ^{
        char flags = 0;
        for (NSNumber *n in keys) {
            short vk = n.shortValue;
            MLPKeyDown(vk, flags);
            if (vk == MLP_VK_LSHIFT) flags |= MODIFIER_SHIFT;
            else if (vk == MLP_VK_LCONTROL) flags |= MODIFIER_CTRL;
            else if (vk == MLP_VK_LMENU) flags |= MODIFIER_ALT;
            else if (vk == MLP_VK_LWIN) flags |= MODIFIER_META;
        }
        usleep(30 * 1000);
        for (NSNumber *n in keys.reverseObjectEnumerator) {
            short vk = n.shortValue;
            if (vk == MLP_VK_LSHIFT) flags &= ~MODIFIER_SHIFT;
            else if (vk == MLP_VK_LCONTROL) flags &= ~MODIFIER_CTRL;
            else if (vk == MLP_VK_LMENU) flags &= ~MODIFIER_ALT;
            else if (vk == MLP_VK_LWIN) flags &= ~MODIFIER_META;
            MLPKeyUp(vk, flags);
        }
    });
}

+ (NSArray<NSNumber *> *)parseCombo:(NSString *)combo {
    static NSDictionary<NSString *, NSNumber *> *names;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSMutableDictionary *d = [@{
            @"CTRL": @(MLP_VK_LCONTROL), @"CONTROL": @(MLP_VK_LCONTROL),
            @"ALT": @(MLP_VK_LMENU), @"SHIFT": @(MLP_VK_LSHIFT),
            @"WIN": @(MLP_VK_LWIN), @"WINDOWS": @(MLP_VK_LWIN), @"META": @(MLP_VK_LWIN), @"CMD": @(MLP_VK_LWIN),
            @"ESC": @(MLP_VK_ESCAPE), @"ESCAPE": @(MLP_VK_ESCAPE), @"TAB": @(MLP_VK_TAB),
            @"ENTER": @(MLP_VK_RETURN), @"RETURN": @(MLP_VK_RETURN),
            @"BACKSPACE": @(MLP_VK_BACK), @"BKSP": @(MLP_VK_BACK),
            @"DEL": @(MLP_VK_DELETE), @"DELETE": @(MLP_VK_DELETE), @"INS": @(MLP_VK_INSERT), @"INSERT": @(MLP_VK_INSERT),
            @"SPACE": @(MLP_VK_SPACE), @"HOME": @(MLP_VK_HOME), @"END": @(MLP_VK_END),
            @"PGUP": @(MLP_VK_PRIOR), @"PAGEUP": @(MLP_VK_PRIOR), @"PGDN": @(MLP_VK_NEXT), @"PAGEDOWN": @(MLP_VK_NEXT),
            @"LEFT": @(MLP_VK_LEFT), @"RIGHT": @(MLP_VK_RIGHT), @"UP": @(MLP_VK_UP), @"DOWN": @(MLP_VK_DOWN),
            @"PRTSC": @(MLP_VK_SNAPSHOT), @"PRINTSCREEN": @(MLP_VK_SNAPSHOT),
        } mutableCopy];
        for (int i = 1; i <= 24; i++) d[[NSString stringWithFormat:@"F%d", i]] = @(MLP_VK_F1 + i - 1);
        for (char c = 'A'; c <= 'Z'; c++) d[[NSString stringWithFormat:@"%c", c]] = @(c);
        for (char c = '0'; c <= '9'; c++) d[[NSString stringWithFormat:@"%c", c]] = @(c);
        names = d;
    });

    NSMutableArray *out = [NSMutableArray array];
    for (NSString *raw in [combo componentsSeparatedByString:@"+"]) {
        NSString *t = [[raw stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet] uppercaseString];
        t = [t stringByReplacingOccurrencesOfString:@" " withString:@""];
        if (t.length == 0) return nil;
        NSNumber *vk = names[t];
        if (vk == nil) return nil;
        [out addObject:vk];
    }
    return out.count > 0 ? out : nil;
}

#pragma mark Sticky modifiers

+ (MLPStickyState)stickyStateFor:(MLPModifiers)mod {
    int i = MLPModIndex(mod);
    return i < 0 ? MLPStickyOff : sSticky[i];
}

+ (void)tapSticky:(MLPModifiers)mod {
    int i = MLPModIndex(mod);
    if (i < 0) return;
    NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
    switch (sSticky[i]) {
        case MLPStickyOff:
            sSticky[i] = MLPStickyOnce;
            break;
        case MLPStickyOnce:
            sSticky[i] = (now - sLastTap[i] < 0.4) ? MLPStickyLocked : MLPStickyOff;
            break;
        case MLPStickyLocked:
            sSticky[i] = MLPStickyOff;
            break;
    }
    sLastTap[i] = now;
    [[NSNotificationCenter defaultCenter] postNotificationName:MLPModifiersDidChangeNotification object:nil];
}

+ (MLPModifiers)activeStickyModifiers {
    MLPModifiers m = 0;
    for (int i = 0; i < 4; i++) {
        if (sSticky[i] != MLPStickyOff) m |= kAllMods[i];
    }
    return m;
}

+ (void)consumeOnceModifiers {
    BOOL changed = NO;
    for (int i = 0; i < 4; i++) {
        if (sSticky[i] == MLPStickyOnce) { sSticky[i] = MLPStickyOff; changed = YES; }
    }
    if (changed) {
        [[NSNotificationCenter defaultCenter] postNotificationName:MLPModifiersDidChangeNotification object:nil];
    }
}

+ (void)clearStickyModifiers {
    for (int i = 0; i < 4; i++) sSticky[i] = MLPStickyOff;
    [[NSNotificationCenter defaultCenter] postNotificationName:MLPModifiersDidChangeNotification object:nil];
}

@end
