//
//  LayoutEditorViewController.h
//  Cyanide
//
//  Home Screen layout editor with a schematic preview. Edits stay in this
//  screen until Apply; leaving any other way discards them.
//

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface LayoutEditorViewController : UIViewController

// onApply runs on the main thread after the values are saved. It returns a
// status line to show in the editor.
- (instancetype)initWithApplyHandler:(NSString *(^)(UIViewController *editor))onApply;
- (void)showStatus:(NSString *)status;

@end

NS_ASSUME_NONNULL_END
