// Standalone test helper. It does not ship in the application bundle.
#include <libproc.h>
#include <sys/resource.h>
#include <stdio.h>
#include <stdlib.h>
#include <time.h>
#include <unistd.h>
#include <mach/mach_time.h>

static double now(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return ts.tv_sec + ts.tv_nsec / 1e9;
}
static struct rusage_info_v4 info(int pid) {
    struct rusage_info_v4 data;
    if(proc_pid_rusage(pid, RUSAGE_INFO_V4, (rusage_info_t *)&data) != 0) {
        perror("proc_pid_rusage");
        exit(1);
    }
    return data;
}
int main(int argc,char **argv) {
    if(argc != 3) return 2;
    const int pid=atoi(argv[1]), seconds=atoi(argv[2]);
    if(seconds <= 0) return 2;
    mach_timebase_info_data_t base; mach_timebase_info(&base);
    double tick = (double)base.numer / base.denom / 1e9;
    double start=now(), t=start, maxCPU=0, sumFoot=0, maxFoot=0;
    struct rusage_info_v4 first=info(pid), last=first;
    printf("seconds,cpu_pct,footprint_MiB,rss_MiB,read_B,write_B,logical_write_B,wakeups\n");
    for(int i=1;i<=seconds;i++) {
        sleep(1);
        struct rusage_info_v4 x=info(pid);
        double secondsNow=now(), cpu=(x.ri_user_time+x.ri_system_time-last.ri_user_time-last.ri_system_time)*tick*100/(secondsNow-t);
        double foot = x.ri_phys_footprint/1048576.;
        sumFoot += foot;
        if(foot>maxFoot)maxFoot=foot;
        if(cpu>maxCPU)maxCPU=cpu;
        printf("%.2f,%.4f,%.2f,%.2f,%llu,%llu,%llu,%llu\n", secondsNow-start,cpu,foot,x.ri_resident_size/1048576.,
               x.ri_diskio_bytesread-first.ri_diskio_bytesread,x.ri_diskio_byteswritten-first.ri_diskio_byteswritten,
               x.ri_logical_writes-first.ri_logical_writes,x.ri_interrupt_wkups-first.ri_interrupt_wkups);
        fflush(stdout);
        last=x; t=secondsNow;
    }
    printf("elapsed=%.2f cpu_pct=%.4f max_cpu_pct=%.4f avg_foot_MiB=%.2f max_foot_MiB=%.2f initial_foot_MiB=%.2f last_foot_MiB=%.2f read_B=%llu written_B=%llu logical_B=%llu irq_wakes=%llu\n",
        t-start,(last.ri_user_time+last.ri_system_time-first.ri_user_time-first.ri_system_time)*tick*100/(t-start),maxCPU,sumFoot/seconds,maxFoot,first.ri_phys_footprint/1048576.,last.ri_phys_footprint/1048576.,
        last.ri_diskio_bytesread-first.ri_diskio_bytesread,last.ri_diskio_byteswritten-first.ri_diskio_byteswritten,
        last.ri_logical_writes-first.ri_logical_writes,last.ri_interrupt_wkups-first.ri_interrupt_wkups);
}
