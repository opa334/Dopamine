LOG = ../Dopamine/UI/Log
BUILD = ../build/tests
CFLAGS += -std=gnu17 -Wall -Wextra -Werror -UNDEBUG -I$(LOG)

.PHONY: test pipe capture

test: pipe capture

pipe: $(BUILD)/DOLogPipeTests
	$<

capture: $(BUILD)/DOLogCaptureTests
	$<

$(BUILD):
	mkdir -p $@

$(BUILD)/DOLogPipe.o: $(LOG)/DOLogPipe.c $(LOG)/DOLogPipe.h | $(BUILD)
	$(CC) $(CFLAGS) -c $< -o $@

$(BUILD)/DOLogPipeTests: DOLogPipeTests.c $(BUILD)/DOLogPipe.o
	$(CC) $(CFLAGS) $^ -o $@

$(BUILD)/DOLogCaptureTests: DOLogCaptureTests.m $(LOG)/DOLogCapture.m $(LOG)/DOLogCapture.h $(BUILD)/DOLogPipe.o
	$(CC) $(CFLAGS) -fobjc-arc -fblocks -framework Foundation $(filter %.m %.o,$^) -o $@
