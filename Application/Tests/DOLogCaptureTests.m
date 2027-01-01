#import "DOLogCapture.h"
#include <assert.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

static void testNoReaders(dispatch_block_t next)
{
    DOLogCapture *capture = [[DOLogCapture alloc] initWithHandler:^(NSString *line) {
        (void)line;
        abort();
    }];
    assert(![capture captureDescriptor:-1]);
    [capture finishWithCompletion:^{
        dispatch_assert_queue(dispatch_get_main_queue());
        next();
    }];
}

static void testDecoding(dispatch_block_t next)
{
    FILE *file = tmpfile();
    assert(file);
    int fd = fileno(file);
    NSMutableArray<NSString *> *lines = [NSMutableArray new];
    DOLogCapture *capture = [[DOLogCapture alloc] initWithHandler:^(NSString *line) {
        [lines addObject:line];
    }];

    assert([capture captureDescriptor:fd]);
    assert([capture captureDescriptor:fd]);
    static const char input[] = "a\0b\n\xf0\x9f\x8c\x8d\r\n\n\xff\nlast";
    for (size_t i = 0; i < sizeof(input) - 1; i++)
        assert(write(fd, input + i, 1) == 1);

    [capture finishWithCompletion:^{
        dispatch_assert_queue(dispatch_get_main_queue());
        assert(![capture captureDescriptor:fd]);
        assert(lines.count == 5);
        assert(lines[0].length == 3 && [lines[0] characterAtIndex:1] == 0);
        assert([lines[1] isEqualToString:@"\U0001F30D"]);
        assert([lines[2] isEqualToString:@""]);
        assert([lines[3] isEqualToString:@"\u00ff"]);
        assert([lines[4] isEqualToString:@"last"]);

        char output[sizeof(input)];
        assert(write(fd, "!", 1) == 1);
        assert(lseek(fd, 0, SEEK_SET) == 0);
        assert(read(fd, output, sizeof(output)) == sizeof(output));
        assert(!memcmp(output, input, sizeof(input) - 1));
        assert(output[sizeof(output) - 1] == '!');
        fclose(file);
        next();
    }];
}

static void testConcurrentOutput(dispatch_block_t next)
{
    const int count = 5000;
    FILE *out = tmpfile();
    FILE *err = tmpfile();
    assert(out && err);
    int descriptors[] = {fileno(out), fileno(err)};
    NSMutableArray<NSString *> *lines = [NSMutableArray new];
    DOLogCapture *capture = [[DOLogCapture alloc] initWithHandler:^(NSString *line) {
        @synchronized (lines) {
            [lines addObject:line];
        }
    }];

    dispatch_group_t writers = dispatch_group_create();
    dispatch_queue_t queue = dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0);
    for (int stream = 0; stream < 2; stream++) {
        int fd = descriptors[stream];
        assert([capture captureDescriptor:fd]);
        dispatch_group_async(writers, queue, ^{
            for (int i = 0; i < count; i++) {
                char line[64];
                int length = snprintf(line, sizeof(line), "%d:%d\n", stream, i);
                assert(write(fd, line, length) == length);
            }
            assert(write(fd, "end", 3) == 3);
        });
    }

    dispatch_group_notify(writers, queue, ^{
        [capture finishWithCompletion:^{
            dispatch_assert_queue(dispatch_get_main_queue());
            assert(lines.count == (NSUInteger)(count + 1) * 2);
            int positions[] = {0, 0};
            int tails = 0;
            for (NSString *line in lines) {
                if ([line isEqualToString:@"end"]) {
                    tails++;
                    continue;
                }

                int stream = [line hasPrefix:@"0:"] ? 0 : 1;
                NSString *expected = [NSString stringWithFormat:@"%d:%d", stream, positions[stream]++];
                assert([line isEqualToString:expected]);
            }
            assert(tails == 2);
            assert(positions[0] == count && positions[1] == count);
            fclose(out);
            fclose(err);
            next();
        }];
    });
}

int main(void)
{
    alarm(30);
    dispatch_async(dispatch_get_main_queue(), ^{
        testNoReaders(^{
            testDecoding(^{
                testConcurrentOutput(^{
                    puts("Log capture tests passed");
                    exit(0);
                });
            });
        });
    });
    dispatch_main();
}
