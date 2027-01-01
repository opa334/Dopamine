#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface DOLogCapture : NSObject

- (instancetype)initWithHandler:(void (^)(NSString *line))handler;
- (BOOL)captureDescriptor:(int)fd;
- (void)finishWithCompletion:(dispatch_block_t)completion;

@end

NS_ASSUME_NONNULL_END
