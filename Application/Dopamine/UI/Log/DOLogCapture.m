#import "DOLogCapture.h"
#import "DOLogPipe.h"

@implementation DOLogCapture {
    void (^_handler)(NSString *);
    NSMutableDictionary<NSNumber *, dispatch_source_t> *_sources;
    dispatch_group_t _readers;
}

- (instancetype)initWithHandler:(void (^)(NSString *))handler
{
    self = [super init];
    if (self) {
        _handler = [handler copy];
        _sources = [NSMutableDictionary new];
        _readers = dispatch_group_create();
    }
    return self;
}

static void sendLine(const char *bytes, size_t length, void *context)
{
    @autoreleasepool {
        NSString *line = [[NSString alloc] initWithBytes:bytes length:length encoding:NSUTF8StringEncoding];
        if (!line)
            line = [[NSString alloc] initWithBytes:bytes length:length encoding:NSISOLatin1StringEncoding];
        void (^handler)(NSString *) = (__bridge id)context;
        handler(line);
    }
}

- (BOOL)captureDescriptor:(int)fd
{
    if (!_sources)
        return NO;
    if (_sources[@(fd)])
        return YES;

    DOLogPipe *pipe = DOLogPipeOpen(fd, sendLine, (__bridge void *)_handler);
    if (!pipe)
        return NO;

    dispatch_queue_t queue = dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0);
    dispatch_source_t source = dispatch_source_create(DISPATCH_SOURCE_TYPE_READ, DOLogPipeReadDescriptor(pipe), 0, queue);
    if (!source) {
        DOLogPipeClose(pipe);
        return NO;
    }

    dispatch_group_t readers = _readers;
    dispatch_group_enter(readers);
    __weak dispatch_source_t weakSource = source;
    dispatch_source_set_event_handler(source, ^{
        if (DOLogPipeRead(pipe) < 0) {
            dispatch_source_t reader = weakSource;
            if (reader)
                dispatch_source_cancel(reader);
        }
    });

    void (^handler)(NSString *) = _handler;
    dispatch_source_set_cancel_handler(source, ^{
        // Keep the callback alive through the last read, even if the owner is gone.
        (void)handler;
        DOLogPipeClose(pipe);
        dispatch_group_leave(readers);
    });
    _sources[@(fd)] = source;
    dispatch_resume(source);
    return YES;
}

- (void)finishWithCompletion:(dispatch_block_t)completion
{
    for (dispatch_source_t source in _sources.allValues)
        dispatch_source_cancel(source);
    _sources = nil;
    dispatch_group_notify(_readers, dispatch_get_main_queue(), completion);
}

- (void)dealloc
{
    for (dispatch_source_t source in _sources.allValues)
        dispatch_source_cancel(source);
}

@end
