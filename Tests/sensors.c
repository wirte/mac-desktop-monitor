#include "../Sources/Readings.h"
#include <stdio.h>
#include <assert.h>
#include <unistd.h>
int main(void) {
    uint32_t wifi = wifiPort();
    printf("wifi index %u\n", wifi);
    for(int n=0;n<3;n++) {
        ProcessorTicks cpu;
        MemoryInfo memory;
        DiskSpace space;
        DiskTotals io;
        PortTotals ports[16];
        assert(readProcessor(&cpu)); assert(readMemory(&memory));
        assert(readDiskSpace(&space)); assert(readDiskTotals(&io));
        int count = readPorts(ports,16);
        printf("CPU %u %u %u %u | Memory %.2f / %.0f GiB | Available %.1f / %.1f GB | read %llu write %llu\n",
            cpu.user,cpu.system,cpu.nice,cpu.idle, memory.used/1073741824.,memory.total/1073741824.,
            space.available/1e9, space.total/1e9,io.readBytes,io.writtenBytes);
        assert(count>=0);
        for(int i=0;i<count;i++) printf("index %u: received %llu sent %llu\n",ports[i].index,ports[i].received,ports[i].sent);
        if(n<2) sleep(1);
    }
    return 0;
}
