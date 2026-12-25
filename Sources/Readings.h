#pragma once
#include <stdint.h>
#include <stdbool.h>

typedef struct { uint32_t user, system, nice, idle; } ProcessorTicks;
typedef struct { uint64_t used, total; } MemoryInfo;
typedef struct { uint32_t index; uint64_t received, sent; } PortTotals;
typedef struct { uint64_t readBytes, writtenBytes; } DiskTotals;
typedef struct { uint64_t total, available; } DiskSpace;

bool readProcessor(ProcessorTicks *ticks);
bool readMemory(MemoryInfo *memory);
int readPorts(PortTotals *ports, int capacity);
uint32_t wifiPort(void);
bool readDiskTotals(DiskTotals *totals);
bool readDiskSpace(DiskSpace *space);
