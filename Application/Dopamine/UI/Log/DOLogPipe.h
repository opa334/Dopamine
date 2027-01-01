#ifndef DOLogPipe_h
#define DOLogPipe_h

#include <stddef.h>

typedef struct DOLogPipe DOLogPipe;
typedef void (*DOLogLineHandler)(const char *bytes, size_t length, void *context);

DOLogPipe *DOLogPipeOpen(int fd, DOLogLineHandler handler, void *context);
int DOLogPipeReadDescriptor(DOLogPipe *pipe);
// Returns the byte count, 0 when idle and -1 at EOF or on a read error.
int DOLogPipeRead(DOLogPipe *pipe);
void DOLogPipeClose(DOLogPipe *pipe);

#endif
