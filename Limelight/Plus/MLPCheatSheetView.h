//
//  MLPCheatSheetView.h
//  Moonlight+
//
//  Gesture cheat sheet overlay (Arabic + English). Shown on the first
//  stream and from the "?" button. Tap anywhere to close.
//

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface MLPCheatSheetView : UIView

+ (void)showInView:(UIView *)view absoluteTouchMode:(BOOL)absolute;

@end

NS_ASSUME_NONNULL_END
