#import <UIKit/UIKit.h>
#import "GeneratedPluginRegistrant.h"

#import "bridge_generated.h"

// Flutter 3.24 applies keyboardAppearance when attaching an editor. Update
// the optional UIKit trait in place so a style change keeps the same client.
static inline BOOL RuangRefreshKeyboard(UIView *view, UIKeyboardAppearance appearance) {
    if (view.isFirstResponder && [view conformsToProtocol:@protocol(UITextInput)] &&
        [view respondsToSelector:@selector(keyboardAppearance)] &&
        [view respondsToSelector:@selector(setKeyboardAppearance:)]) {
        UIView<UITextInputTraits> *input = (UIView<UITextInputTraits> *)view;
        if (input.keyboardAppearance != appearance) {
            input.keyboardAppearance = appearance;
            [input reloadInputViews];
        }
        return YES;
    }
    for (UIView *child in view.subviews) {
        if (RuangRefreshKeyboard(child, appearance)) return YES;
    }
    return NO;
}
