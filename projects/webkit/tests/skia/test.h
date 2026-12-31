// What the parts of the port's Skia test (check.sh here) share: each
// compares the port's version of something with Skia's own.
#pragma once

#include <stdint.h>
#include <stdio.h>

// The same numbers in every run.
uint32_t random32();
void setRandom(uint32_t seed);
// This thread's CPU time.
double milliseconds();
// Counts a failure: the program's exit status.
void fail();
// Prints how many of PIXELS differ; if any does, it is a failure.
void report(const char* what, long different, long pixels);
// Prints the CPU time a pixel in milliseconds, Skia's and the port's.
void time(const char* what, double before, double after);

void testMasks();
void timeMasks();
void testBlurs();
void timeBlurs();
// Before the port's routines are installed.
void watchFloats();
void testPipelines();
void timePipelines();
