#import <UIKit/UIKit.h>
#import <stdint.h>
#import <stdlib.h>
#import <string.h>

typedef void (*RuangClipboardReply)(uint8_t *bytes, intptr_t length);

static const NSUInteger maxBytes = 8 * 1024 * 1024;

static BOOL foreground(void) {
    return UIApplication.sharedApplication.applicationState == UIApplicationStateActive;
}

// Exactly one reply. Zero means there was no image, negative means stop.
// The Dart listener owns any returned malloc buffer.
__attribute__((visibility("default")))
void RuangReadClipboardPng(RuangClipboardReply reply) {
    if (reply == NULL) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!foreground()) {
            reply(NULL, -1);
            return;
        }
        UIPasteboard *board = UIPasteboard.generalPasteboard;
        NSInteger revision = board.changeCount;
        if (!board.hasImages) {
            reply(NULL, 0);
            return;
        }
        UIImage *image = board.image;
        CGImageRef pixels = image.CGImage;
        if (!pixels || image.images.count > 1 || board.changeCount != revision ||
            !foreground()) {
            reply(NULL, -1);
            return;
        }
        size_t width = CGImageGetWidth(pixels), height = CGImageGetHeight(pixels);
        if (!width || !height || width > 8192 || height > 8192 ||
            width * height > 16777216) {
            reply(NULL, -1);
            return;
        }
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            @autoreleasepool {
                NSData *png = UIImagePNGRepresentation(image);
                NSUInteger length = png.length;
                if (!length || length > maxBytes) {
                    reply(NULL, -1);
                    return;
                }
                uint8_t *copy = malloc(length);
                if (!copy) {
                    reply(NULL, -1);
                    return;
                }
                memcpy(copy, png.bytes, length);
                reply(copy, (intptr_t)length);
            }
        });
    });
}

// Flutter's generic text clipboard setter may sync to other Apple devices.
__attribute__((visibility("default")))
void RuangCopyLocalText(const uint8_t *bytes, intptr_t length, RuangClipboardReply reply) {
    if (reply == NULL) return;
    if (!bytes || length < 1 || (NSUInteger)length > maxBytes) {
        reply(NULL, -1);
        return;
    }
    NSString *text = [[NSString alloc] initWithBytes:bytes
                                             length:(NSUInteger)length
                                           encoding:NSUTF8StringEncoding];
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!text.length || !foreground()) {
            reply(NULL, -1);
            return;
        }
        [UIPasteboard.generalPasteboard setItems:@[@{@"public.utf8-plain-text": text}]
                                         options:@{UIPasteboardOptionLocalOnly: @YES}];
        reply(NULL, 1);
    });
}
