#include "Readings.h"
#include <IOKit/IOKitLib.h>
#include <SystemConfiguration/SystemConfiguration.h>
#include <ifaddrs.h>
#include <mach/mach.h>
#include <net/if.h>
#include <net/route.h>
#include <netinet/in.h>
#include <sys/mount.h>
#include <sys/sysctl.h>
#include <stdlib.h>
#include <string.h>

bool readProcessor(ProcessorTicks *ticks) {
    host_cpu_load_info_data_t info = {0};
    mach_msg_type_number_t count = HOST_CPU_LOAD_INFO_COUNT;
    host_t host = mach_host_self();
    kern_return_t status = host_statistics(host, HOST_CPU_LOAD_INFO, (host_info_t)&info, &count);
    mach_port_deallocate(mach_task_self(), host);
    if (status != KERN_SUCCESS) return false;
    *ticks = (ProcessorTicks){info.cpu_ticks[CPU_STATE_USER], info.cpu_ticks[CPU_STATE_SYSTEM],
                             info.cpu_ticks[CPU_STATE_NICE], info.cpu_ticks[CPU_STATE_IDLE]};
    return true;
}

bool readMemory(MemoryInfo *memory) {
    vm_statistics64_data_t vm = {0};
    mach_msg_type_number_t count = HOST_VM_INFO64_COUNT;
    host_t host = mach_host_self();
    kern_return_t status = host_statistics64(host, HOST_VM_INFO64, (host_info64_t)&vm, &count);
    mach_port_deallocate(mach_task_self(), host);
    uint64_t total = 0;
    size_t length = sizeof(total);
    if (status != KERN_SUCCESS || sysctlbyname("hw.memsize", &total, &length, NULL, 0) || !total) return false;
    // Exclude file cache and purgeable pages. Compressed pages occupy physical RAM only once.
    uint64_t pages = (uint64_t)vm.internal_page_count + vm.wire_count + vm.compressor_page_count;
    if (pages > vm.purgeable_count) pages -= vm.purgeable_count;
    *memory = (MemoryInfo){pages * (uint64_t)vm_kernel_page_size, total};
    return true;
}

uint32_t wifiPort(void) {
    CFArrayRef all = SCNetworkInterfaceCopyAll();
    if (!all) return 0;
    uint32_t index = 0;
    for (CFIndex i = 0; i < CFArrayGetCount(all); i++) {
        SCNetworkInterfaceRef port = CFArrayGetValueAtIndex(all, i);
        CFStringRef type = SCNetworkInterfaceGetInterfaceType(port);
        CFStringRef name = SCNetworkInterfaceGetBSDName(port);
        char buf[IF_NAMESIZE];
        if (name && type && CFEqual(type, kSCNetworkInterfaceTypeIEEE80211) &&
            CFStringGetCString(name, buf, sizeof(buf), kCFStringEncodingUTF8)) {
            index = if_nametoindex(buf);
            break;
        }
    }
    CFRelease(all);
    return index;
}

static bool hasAddress(const struct ifaddrs *a) {
    if (!a->ifa_addr || !(a->ifa_flags & IFF_UP) || !(a->ifa_flags & IFF_RUNNING)) return false;
    if (a->ifa_addr->sa_family == AF_INET) {
        uint32_t ip = ntohl(((const struct sockaddr_in *)a->ifa_addr)->sin_addr.s_addr);
        return ip && (ip >> 16) != 0xa9fe;
    }
    if (a->ifa_addr->sa_family == AF_INET6) {
        const struct in6_addr *ip = &((const struct sockaddr_in6 *)a->ifa_addr)->sin6_addr;
        return !IN6_IS_ADDR_LINKLOCAL(ip) && !IN6_IS_ADDR_UNSPECIFIED(ip);
    }
    return false;
}

int readPorts(PortTotals *ports, int capacity) {
    // Keep one entry per configured physical interface. utun and lo0 would double count traffic.
    struct ifaddrs *list = NULL;
    if (getifaddrs(&list) != 0) return -1;
    int used = 0;
    for (const struct ifaddrs *a = list; a && used < capacity; a = a->ifa_next) {
        if (strncmp(a->ifa_name, "en", 2) && strncmp(a->ifa_name, "pdp_ip", 6)) continue;
        if (!hasAddress(a)) continue;
        unsigned idx = if_nametoindex(a->ifa_name);
        if (!idx) continue;
        int i = 0;
        while (i < used && ports[i].index != idx) i++;
        if (i == used) ports[used++] = (PortTotals){.index = idx};
    }
    freeifaddrs(list);
    if (!used) return 0;

    // NET_RT_IFLIST2 exposes 64-bit counters, unlike ifaddrs' legacy data structure.
    int mib[] = {CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0};
    size_t size = 0;
    if (sysctl(mib, 6, NULL, &size, NULL, 0) < 0) return -1;
    size += 4096;
    char *bytes = malloc(size);
    if (!bytes || sysctl(mib, 6, bytes, &size, NULL, 0) < 0) {
        free(bytes);
        return -1;
    }
    int found = 0;
    for (size_t pos = 0; pos + 4 <= size;) {
        uint16_t length;
        memcpy(&length, bytes + pos, sizeof(length));
        if (length < 4 || length > size - pos) break;
        if (bytes[pos + 3] == RTM_IFINFO2 && length >= sizeof(struct if_msghdr2)) {
            struct if_msghdr2 h;
            memcpy(&h, bytes + pos, sizeof(h));
            for (int i = 0; i < used; i++) {
                if (h.ifm_index == ports[i].index) {
                    ports[i].received = h.ifm_data.ifi_ibytes;
                    ports[i].sent = h.ifm_data.ifi_obytes;
                    found++;
                    break;
                }
            }
        }
        pos += length;
    }
    free(bytes);
    return found == used ? used : -1;
}

bool readDiskSpace(DiskSpace *space) {
    struct statfs fs;
    if (statfs("/System/Volumes/Data", &fs) && statfs("/", &fs)) return false;
    if (!fs.f_blocks || !fs.f_bsize || fs.f_bavail > fs.f_blocks) return false;
    *space = (DiskSpace){fs.f_blocks * fs.f_bsize, fs.f_bavail * fs.f_bsize};
    return true;
}

static bool isInternal(io_registry_entry_t entry) {
    io_registry_entry_t parent;
    if (IORegistryEntryGetParentEntry(entry, kIOServicePlane, &parent) != KERN_SUCCESS) return false;
    CFDictionaryRef props = IORegistryEntryCreateCFProperty(parent, CFSTR("Protocol Characteristics"), NULL, 0);
    IOObjectRelease(parent);
    if (!props) return false;
    CFStringRef location = CFDictionaryGetValue(props, CFSTR("Physical Interconnect Location"));
    bool internal = location && CFEqual(location, CFSTR("Internal"));
    CFRelease(props);
    return internal;
}

bool readDiskTotals(DiskTotals *totals) {
    io_iterator_t iter;
    if (IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOBlockStorageDriver"),
                                     &iter) != KERN_SUCCESS) return false;
    *totals = (DiskTotals){0};
    bool valid = false;
    io_registry_entry_t driver;
    while ((driver = IOIteratorNext(iter))) {
        if (isInternal(driver)) {
            CFDictionaryRef stats = IORegistryEntryCreateCFProperty(driver, CFSTR("Statistics"), NULL, 0);
            if (stats) {
                CFNumberRef read = CFDictionaryGetValue(stats, CFSTR("Bytes (Read)"));
                CFNumberRef write = CFDictionaryGetValue(stats, CFSTR("Bytes (Write)"));
                int64_t r, w;
                if (read && write && CFNumberGetValue(read, kCFNumberSInt64Type, &r) &&
                    CFNumberGetValue(write, kCFNumberSInt64Type, &w) && r >= 0 && w >= 0) {
                    totals->readBytes += r;
                    totals->writtenBytes += w;
                    valid = true;
                }
                CFRelease(stats);
            }
        }
        IOObjectRelease(driver);
    }
    IOObjectRelease(iter);
    return valid;
}
