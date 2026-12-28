#import "RuangClipboard.h"
#import <UIKit/UIKit.h>

static const NSUInteger maxBytes = 8 * 1024 * 1024;

static BOOL foreground(void) {
    return UIApplication.sharedApplication.applicationState == UIApplicationStateActive;
}

static FlutterError *unavailable(void) {
    return [FlutterError errorWithCode:@"clipboard_unavailable" message:nil details:nil];
}

@implementation RuangClipboard

// Called on the main queue. Only a missing image allows a text fallback.
+ (void)readPng:(FlutterResult)reply {
    if (!foreground()) {
        reply(unavailable());
        return;
    }
    UIPasteboard *board = UIPasteboard.generalPasteboard;
    NSInteger revision = board.changeCount;
    if (!board.hasImages) {
        reply(nil);
        return;
    }
    UIImage *image = board.image;
    CGImageRef pixels = image.CGImage;
    if (!pixels || image.images.count > 1 || board.changeCount != revision ||
        !foreground()) {
        reply(unavailable());
        return;
    }
    size_t width = CGImageGetWidth(pixels), height = CGImageGetHeight(pixels);
    if (!width || !height || width > 8192 || height > 8192 ||
        width * height > 16777216) {
        reply(unavailable());
        return;
    }
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        @autoreleasepool {
            NSData *png = UIImagePNGRepresentation(image);
            dispatch_async(dispatch_get_main_queue(), ^{
                if (!png.length || png.length > maxBytes || !foreground() ||
                    board.changeCount != revision) {
                    reply(unavailable());
                    return;
                }
                reply([FlutterStandardTypedData typedDataWithBytes:png]);
            });
        }
    });
}

+ (BOOL)copyLocalText:(NSData *)data {
    if (!data.length || data.length > maxBytes || !foreground()) return NO;
    NSString *text = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    if (!text.length) return NO;
    [UIPasteboard.generalPasteboard setItems:@[@{@"public.utf8-plain-text": text}]
                                     options:@{UIPasteboardOptionLocalOnly: @YES}];
    return YES;
}

@end
