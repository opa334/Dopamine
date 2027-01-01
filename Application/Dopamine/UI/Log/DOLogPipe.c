#include "DOLogPipe.h"
#include <errno.h>
#include <fcntl.h>
#include <stdbool.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <unistd.h>

#define MAX_LINE_LENGTH (64 * 1024)
#define READ_SIZE 4096

struct DOLogPipe {
    int fd;
    int flags;
    int original;
    int reader;
#ifdef F_SETNOSIGPIPE
    int noSigPipe;
#endif
    DOLogLineHandler handler;
    void *context;
    bool forward;
    bool continuation;
    size_t length;
    char line[MAX_LINE_LENGTH];
};

static int replaceDescriptor(int source, int target)
{
    int result;
    do {
        result = dup2(source, target);
    } while (result == -1 && errno == EINTR);
    return result;
}

DOLogPipe *DOLogPipeOpen(int fd, DOLogLineHandler handler, void *context)
{
    int flags = fcntl(fd, F_GETFD);
    if (flags < 0)
        return NULL;

    DOLogPipe *stream = calloc(1, sizeof(*stream));
    if (!stream)
        return NULL;

    stream->fd = fd;
    stream->flags = flags;
    stream->handler = handler;
    stream->context = context;
    stream->forward = true;
    stream->original = fcntl(fd, F_DUPFD_CLOEXEC, 3);
    if (stream->original == -1)
        goto fail;

    int ends[2];
    if (pipe(ends) == -1)
        goto fail;

    int readFlags = fcntl(ends[0], F_GETFL);
    if (readFlags == -1 || fcntl(ends[0], F_SETFL, readFlags | O_NONBLOCK) == -1 ||
        fcntl(ends[0], F_SETFD, FD_CLOEXEC) == -1 || fcntl(ends[1], F_SETFD, FD_CLOEXEC) == -1 ||
        replaceDescriptor(ends[1], fd) == -1) {
        close(ends[0]);
        close(ends[1]);
        goto fail;
    }

    close(ends[1]);
    stream->reader = ends[0];
#ifdef F_SETNOSIGPIPE
    stream->noSigPipe = fcntl(stream->original, F_GETNOSIGPIPE);
    if (stream->noSigPipe == 0)
        fcntl(stream->original, F_SETNOSIGPIPE, 1);
#endif
    if (flags && fcntl(fd, F_SETFD, flags) == -1) {
        DOLogPipeClose(stream);
        return NULL;
    }
    return stream;

fail:
    if (stream->original != -1)
        close(stream->original);
    free(stream);
    return NULL;
}

int DOLogPipeReadDescriptor(DOLogPipe *stream)
{
    return stream->reader;
}

static void forwardBytes(DOLogPipe *stream, const char *bytes, size_t length)
{
    while (stream->forward && length) {
        ssize_t count = write(stream->original, bytes, length);
        if (count < 0 && errno == EINTR)
            continue;
        if (count <= 0) {
            if (count == 0 || (errno != EAGAIN && errno != EWOULDBLOCK))
                stream->forward = false;
            return;
        }
        bytes += count;
        length -= count;
    }
}

static void splitLongLine(DOLogPipe *stream, unsigned char next)
{
    size_t end = stream->length;
    // Keep a UTF-8 character together when a line fills the buffer.
    while ((next & 0xc0) == 0x80 && stream->length - end < 3)
        next = stream->line[--end];

    stream->handler(stream->line, end, stream->context);
    stream->continuation = true;
    stream->length -= end;
    memmove(stream->line, stream->line + end, stream->length);
}

static void appendBytes(DOLogPipe *stream, const char *bytes, size_t length)
{
    while (length) {
        const char *newline = memchr(bytes, '\n', length);
        size_t count = newline ? (size_t)(newline - bytes) : length;

        while (count) {
            if (stream->length == sizeof(stream->line))
                splitLongLine(stream, *bytes);

            size_t available = sizeof(stream->line) - stream->length;
            size_t chunk = count < available ? count : available;
            memcpy(stream->line + stream->length, bytes, chunk);
            stream->length += chunk;
            count -= chunk;
            bytes += chunk;
            length -= chunk;
        }

        if (newline) {
            if (stream->length && stream->line[stream->length - 1] == '\r')
                stream->length--;
            if (stream->length || !stream->continuation)
                stream->handler(stream->line, stream->length, stream->context);
            stream->continuation = false;
            stream->length = 0;
            bytes++;
            length--;
        }
    }
}

static int readChunk(DOLogPipe *stream, size_t limit)
{
    char bytes[READ_SIZE];
    ssize_t count;
    do {
        count = read(stream->reader, bytes, limit < sizeof(bytes) ? limit : sizeof(bytes));
    } while (count < 0 && errno == EINTR);

    if (count < 0)
        return errno == EAGAIN || errno == EWOULDBLOCK ? 0 : -1;
    if (!count) {
        stream->fd = -1;
        return -1;
    }

    forwardBytes(stream, bytes, count);
    appendBytes(stream, bytes, count);
    return (int)count;
}

int DOLogPipeRead(DOLogPipe *stream)
{
    return readChunk(stream, READ_SIZE);
}

void DOLogPipeClose(DOLogPipe *stream)
{
    if (stream->fd >= 0 && replaceDescriptor(stream->original, stream->fd) != -1) {
        if (stream->flags)
            fcntl(stream->fd, F_SETFD, stream->flags);
#ifdef F_SETNOSIGPIPE
        if (stream->noSigPipe >= 0)
            fcntl(stream->fd, F_SETNOSIGPIPE, stream->noSigPipe);
#endif
    }

    // A child may still be writing to an inherited copy of the pipe.
    int pending = 0;
    if (ioctl(stream->reader, FIONREAD, &pending) < 0)
        pending = sizeof(stream->line);
    while (pending > 0) {
        int count = readChunk(stream, pending);
        if (count <= 0)
            break;
        pending -= count;
    }
    if (stream->length)
        stream->handler(stream->line, stream->length, stream->context);
    close(stream->reader);
    close(stream->original);
    free(stream);
}
