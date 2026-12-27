// The classes in ScreenSaver.framework that macOS's own screen savers are made of. The framework exports them, but its
// public headers leave them out, so a new version of macOS may change them.

#import <ScreenSaver/ScreenSaver.h>

NS_ASSUME_NONNULL_BEGIN

/// The extension's principal class.
@interface ScreenSaverExtension : NSObject
- (instancetype)init;
@end

/// Provides the picture, one controller to a display.
@interface ScreenSaverViewController : NSViewController
/// The system has finished with this controller.
- (void)invalidate;
@end

/// Provides what's in the Options sheet. The sheet itself belongs to System Settings.
@interface ScreenSaverConfigurationViewController : NSViewController
- (void)configureSheetWillPresent;
/// Asks System Settings to close the sheet.
- (void)configureSheetDidEnd;
@end

NS_ASSUME_NONNULL_END
