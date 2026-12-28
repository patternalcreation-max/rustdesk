#import <Flutter/Flutter.h>

NS_ASSUME_NONNULL_BEGIN

@interface RuangClipboard : NSObject
+ (void)readPng:(FlutterResult)reply NS_SWIFT_NAME(readPng(_:));
+ (BOOL)copyLocalText:(NSData *)data NS_SWIFT_NAME(copyLocalText(_:));
@end

NS_ASSUME_NONNULL_END
