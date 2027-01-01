#include "DOLogPipe.h"
#include <assert.h>
#include <fcntl.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

typedef struct {
    FILE *file;
    int fd;
    DOLogPipe *pipe;
    size_t count;
    size_t lengths[16];
    char *lines[16];
} Capture;

static void recordLine(const char *bytes, size_t length, void *context)
{
    Capture *capture = context;
    assert(capture->count < sizeof(capture->lines) / sizeof(capture->lines[0]));
    size_t i = capture->count++;
    capture->lines[i] = malloc(length + 1);
    assert(capture->lines[i]);
    memcpy(capture->lines[i], bytes, length);
    capture->lines[i][length] = 0;
    capture->lengths[i] = length;
}

static void start(Capture *capture)
{
    capture->file = tmpfile();
    assert(capture->file);
    capture->fd = fileno(capture->file);
    capture->pipe = DOLogPipeOpen(capture->fd, recordLine, capture);
    assert(capture->pipe);
}

static void finish(Capture *capture)
{
    DOLogPipeClose(capture->pipe);
    capture->pipe = NULL;
}

static void dispose(Capture *capture)
{
    assert(!capture->pipe);
    fclose(capture->file);
    for (size_t i = 0; i < capture->count; i++)
        free(capture->lines[i]);
}

static void sendBytes(Capture *capture, const char *bytes, size_t length)
{
    while (length) {
        size_t chunk = length > 512 ? 512 : length;
        ssize_t written = write(capture->fd, bytes, chunk);
        assert(written > 0);
        bytes += written;
        length -= written;
        assert(DOLogPipeRead(capture->pipe) > 0);
    }
}

static void expectOutput(Capture *capture, const char *expected, size_t length)
{
    assert(lseek(capture->fd, 0, SEEK_END) == (off_t)length);
    assert(lseek(capture->fd, 0, SEEK_SET) == 0);
    char bytes[1024];
    while (length) {
        ssize_t n = read(capture->fd, bytes, sizeof(bytes));
        assert(n > 0 && (size_t)n <= length);
        assert(!memcmp(bytes, expected, n));
        length -= n;
        expected += n;
    }
}

static void expectLine(Capture *capture, size_t index, const char *bytes, size_t length)
{
    assert(index < capture->count);
    assert(capture->lengths[index] == length);
    assert(!memcmp(capture->lines[index], bytes, length));
}

static void testFragmentation(void)
{
    const char input[] = "one\r\n\nthree\nfour\r\nlast";
    for (size_t i = 0; i < sizeof(input); i++) {
        Capture capture = {0};
        start(&capture);
        sendBytes(&capture, input, i);
        sendBytes(&capture, input + i, sizeof(input) - 1 - i);
        assert(capture.count == 4);
        finish(&capture);
        assert(capture.count == 5);
        expectLine(&capture, 0, "one", 3);
        expectLine(&capture, 1, "", 0);
        expectLine(&capture, 2, "three", 5);
        expectLine(&capture, 3, "four", 4);
        expectLine(&capture, 4, "last", 4);
        expectOutput(&capture, input, sizeof(input) - 1);
        dispose(&capture);
    }
}

static void testLongLines(void)
{
    const size_t lengths[] = {1022, 1023, 1024, 1025, 4095, 4096, 4097, 65535, 65536};
    for (size_t i = 0; i < sizeof(lengths) / sizeof(lengths[0]); i++) {
        Capture capture = {0};
        start(&capture);
        size_t length = lengths[i];
        char *input = malloc(length + 3);
        assert(input);
        memset(input, 'X', length);
        memcpy(input + length, "\ny\n", 3);
        sendBytes(&capture, input, length + 3);
        finish(&capture);
        assert(capture.count == 2);
        expectLine(&capture, 0, input, length);
        expectLine(&capture, 1, "y", 1);
        expectOutput(&capture, input, length + 3);
        free(input);
        dispose(&capture);
    }
}

static void testMultibyteBoundary(void)
{
    const char *characters[] = {"\xc3\xa9", "\xe2\x82\xac", "\xf0\x9f\x8c\x8d"};
    const size_t boundaries[] = {1023, 4096, 65536};
    for (size_t i = 0; i < sizeof(characters) / sizeof(characters[0]); i++) {
        const char *character = characters[i];
        for (size_t j = 0; j < sizeof(boundaries) / sizeof(boundaries[0]); j++) {
            size_t boundary = boundaries[j];
            for (size_t offset = 1; offset < strlen(character); offset++) {
                Capture capture = {0};
                start(&capture);
                size_t prefix = boundary - offset;
                size_t length = prefix + strlen(character);
                char *input = malloc(length + 1);
                assert(input);
                memset(input, 'a', prefix);
                memcpy(input + prefix, character, strlen(character));
                input[length] = '\n';
                sendBytes(&capture, input, boundary);
                sendBytes(&capture, input + boundary, length + 1 - boundary);
                finish(&capture);
                if (boundary == 65536) {
                    assert(capture.count == 2);
                    expectLine(&capture, 0, input, prefix);
                    expectLine(&capture, 1, character, strlen(character));
                }
                else {
                    assert(capture.count == 1);
                    expectLine(&capture, 0, input, length);
                }
                expectOutput(&capture, input, length + 1);
                free(input);
                dispose(&capture);
            }
        }
    }
}

static void testBinaryData(void)
{
    Capture capture = {0};
    start(&capture);
    const char input[] = "before\0after\n\xff\xfe\nend\r";
    sendBytes(&capture, input, sizeof(input) - 1);
    finish(&capture);
    assert(capture.count == 3);
    expectLine(&capture, 0, input, 12);
    expectLine(&capture, 1, "\xff\xfe", 2);
    expectLine(&capture, 2, "end\r", 4);
    expectOutput(&capture, input, sizeof(input) - 1);
    dispose(&capture);
}

static void testFullLineBeforeCRLF(void)
{
    Capture capture = {0};
    start(&capture);
    size_t length = 65536;
    char *input = malloc(length);
    assert(input);
    memset(input, 's', length);
    sendBytes(&capture, input, length);
    sendBytes(&capture, "\r", 1);
    sendBytes(&capture, "\n", 1);
    finish(&capture);
    assert(capture.count == 1);
    expectLine(&capture, 0, input, length);
    free(input);
    dispose(&capture);
}

static void testPendingAtClose(void)
{
    Capture capture = {0};
    start(&capture);
    assert(DOLogPipeRead(capture.pipe) == 0);
    sendBytes(&capture, "par", 3);
    assert(capture.count == 0);
    assert(write(capture.fd, "tial\nend", 8) == 8);
    int otherWriter = dup(capture.fd);
    assert(otherWriter >= 0);
    finish(&capture);
    close(otherWriter);
    assert(capture.count == 2);
    expectLine(&capture, 0, "partial", 7);
    expectLine(&capture, 1, "end", 3);
    assert(write(capture.fd, "!", 1) == 1);
    expectOutput(&capture, "partial\nend!", 12);
    dispose(&capture);
}

static void testParallelStreams(void)
{
    Capture out = {0}, err = {0};
    start(&out);
    start(&err);
    sendBytes(&out, "out", 3);
    sendBytes(&err, "err", 3);
    sendBytes(&out, "put\n", 4);
    finish(&out);
    sendBytes(&err, "or\n", 3);
    finish(&err);
    assert(out.count == 1 && err.count == 1);
    expectLine(&out, 0, "output", 6);
    expectLine(&err, 0, "error", 5);
    expectOutput(&out, "output\n", 7);
    expectOutput(&err, "error\n", 6);
    dispose(&out);
    dispose(&err);
}

typedef struct {
    int writer;
    int lines;
} LateWriter;

static void writeDuringClose(const char *bytes, size_t length, void *context)
{
    LateWriter *writer = context;
    assert(length == 1 && bytes[0] == 'x');
    writer->lines++;
    if (writer->lines < 10)
        assert(write(writer->writer, "x\n", 2) == 2);
}

static void testShutdownBoundary(void)
{
    FILE *file = tmpfile();
    assert(file);
    int fd = fileno(file);
    LateWriter writer = {0};
    DOLogPipe *pipe = DOLogPipeOpen(fd, writeDuringClose, &writer);
    assert(pipe);
    writer.writer = dup(fd);
    assert(writer.writer >= 0);
    assert(write(fd, "x\n", 2) == 2);
    DOLogPipeClose(pipe);
    assert(writer.lines == 1);
    close(writer.writer);
    fclose(file);
}

static void testDescriptorLifetime(void)
{
    assert(!DOLogPipeOpen(-1, recordLine, NULL));
    Capture capture = {0};
    FILE *file = tmpfile();
    assert(file);
    int fd = fileno(file);
    int firstFree = dup(fd);
    assert(firstFree >= 0);
    close(firstFree);
    for (int i = 0; i < 128; i++) {
        int flags = (i % 2) ? FD_CLOEXEC : 0;
        assert(fcntl(fd, F_SETFD, flags) == 0);
        DOLogPipe *pipe = DOLogPipeOpen(fd, recordLine, &capture);
        assert(pipe);
        int reader = DOLogPipeReadDescriptor(pipe);
        assert(fcntl(reader, F_GETFL) & O_NONBLOCK);
        assert(fcntl(reader, F_GETFD) == FD_CLOEXEC);
        assert(fcntl(fd, F_GETFD) == flags);
        DOLogPipeClose(pipe);
        assert(fcntl(fd, F_GETFD) == flags);
    }
    assert(!capture.count);
    int nextFree = dup(fd);
    assert(nextFree == firstFree);
    close(nextFree);
    fclose(file);
}

static void testBrokenConsole(void)
{
    int ends[2];
    assert(pipe(ends) == 0);
    Capture capture = {.fd = ends[1]};
    capture.pipe = DOLogPipeOpen(capture.fd, recordLine, &capture);
    assert(capture.pipe);
    close(ends[0]);
#ifndef F_SETNOSIGPIPE
    void (*previous)(int) = signal(SIGPIPE, SIG_IGN);
#endif
    sendBytes(&capture, "still here\n", 11);
    sendBytes(&capture, "last", 4);
    finish(&capture);
#ifndef F_SETNOSIGPIPE
    signal(SIGPIPE, previous);
#endif
    assert(capture.count == 2);
    expectLine(&capture, 0, "still here", 10);
    expectLine(&capture, 1, "last", 4);
    close(ends[1]);
    for (size_t i = 0; i < capture.count; i++)
        free(capture.lines[i]);
}

static void testReplacedDescriptor(void)
{
    Capture capture = {0};
    start(&capture);
    sendBytes(&capture, "partial", 7);
    FILE *replacement = tmpfile();
    assert(replacement);
    assert(dup2(fileno(replacement), capture.fd) != -1);
    assert(DOLogPipeRead(capture.pipe) == -1);
    finish(&capture);
    expectLine(&capture, 0, "partial", 7);
    assert(write(capture.fd, "new", 3) == 3);
    assert(lseek(fileno(replacement), 0, SEEK_END) == 3);
    fclose(replacement);
    dispose(&capture);
}

static void testUnterminatedStream(void)
{
    Capture capture = {0};
    start(&capture);
    size_t length = 256 * 1024 + 15;
    char *input = malloc(length);
    assert(input);
    for (size_t i = 0; i < length; i++)
        input[i] = 'a' + i % 26;

    sendBytes(&capture, input, length);
    finish(&capture);
    assert(capture.count == 5);
    size_t offset = 0;
    for (size_t i = 0; i < capture.count; i++) {
        size_t n = capture.lengths[i];
        assert(n > 0 && n <= 65536 && offset + n <= length);
        expectLine(&capture, i, input + offset, n);
        offset += n;
    }
    assert(offset == length);
    expectOutput(&capture, input, length);
    free(input);
    dispose(&capture);
}

int main(void)
{
    testFragmentation();
    testLongLines();
    testMultibyteBoundary();
    testBinaryData();
    testFullLineBeforeCRLF();
    testPendingAtClose();
    testParallelStreams();
    testShutdownBoundary();
    testDescriptorLifetime();
    testBrokenConsole();
    testReplacedDescriptor();
    testUnterminatedStream();
    puts("Log pipe tests passed");
    return 0;
}
