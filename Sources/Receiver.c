#include <CoreFoundation/CFNumber.h>
#include <sys/ioctl.h>
#include "Receiver.h"
#include <IOKit/IOKitLib.h>
#include <IOKit/serial/ioss.h>
#include <fcntl.h>
#include <termios.h>
#include <sys/file.h>
#include <poll.h>
#include <unistd.h>
#include <string.h>

static int usbNumber(io_object_t port, CFStringRef key) {
    CFTypeRef value = IORegistryEntrySearchCFProperty(port, kIOServicePlane, key,
        NULL, kIORegistryIterateRecursively | kIORegistryIterateParents);
    int number = -1;
    if (value) {
        if (CFGetTypeID(value) == CFNumberGetTypeID())
            CFNumberGetValue(value, kCFNumberIntType, &number);
        CFRelease(value);
    }
    return number;
}

static int findReceiver(int openPort) {
    io_iterator_t iter;
    if (IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOSerialBSDClient"), &iter))
        return -2;
    int fd = -1;
    io_object_t port;
    while ((port = IOIteratorNext(iter))) {
        if (usbNumber(port, CFSTR("idVendor")) == 0x054c && usbNumber(port, CFSTR("idProduct")) == 0x0e53) {
            if (!openPort) {
                IOObjectRelease(port);
                IOObjectRelease(iter);
                return 1;
            }
            CFStringRef path = IORegistryEntryCreateCFProperty(port, CFSTR("IOCalloutDevice"), NULL, 0);
            char name[1024];
            fd = -2;
            if (path && CFStringGetCString(path, name, sizeof name, kCFStringEncodingUTF8)) {
                fd = open(name, O_RDWR | O_NOCTTY | O_NONBLOCK | O_CLOEXEC);
                if (fd < 0) fd = -2;
            }
            if (path) CFRelease(path);
        }
        IOObjectRelease(port);
        if (fd != -1) break;
    }
    IOObjectRelease(iter);
    return fd;
}

int sonyPresent(void) { return findReceiver(0); }

// -1 absent, -2 busy or inaccessible
int sonyOpen(void) {
    int fd = findReceiver(1);
    if (fd < 0) return fd;
    struct termios opts;
    if (flock(fd, LOCK_EX|LOCK_NB) || tcgetattr(fd, &opts)) goto fail;
    cfmakeraw(&opts);
    opts.c_cflag |= CLOCAL | CREAD;
    opts.c_cflag &= ~CRTSCTS;
    speed_t speed = 460800;
    if (cfsetspeed(&opts, B9600) || tcsetattr(fd, TCSANOW, &opts) || ioctl(fd, IOSSIOSPEED, &speed)) goto fail;
    return fd;
fail:
    close(fd);
    return -2;
}

static uint8_t checksum(const uint8_t *p, int n) {
    uint8_t sum = 0;
    for (int i=0;i<n;i++) sum += p[i];
    return sum;
}

// MDR GET or timer and Game/Chat SET. Accept only complete matching frames.
int sonyQuery(int fd, uint8_t event, int setting, uint8_t *result) {
    int set = setting >= 0;
    uint8_t request[13] = {1,0,252,8+set,150,195,65,event,1+set,1,0,(uint8_t)setting};
    request[11+set] = checksum(request+4,7+set);
    if (tcflush(fd,TCIFLUSH) || write(fd,request,12+set) != 12+set) return -1;
    uint8_t buf[258];
    int used = 0;
    for (int i=0;i<12 && used < sizeof buf;i++) {
        struct pollfd p = {fd,POLLIN,0};
        int ready = poll(&p,1,used ? 60 : 450);
        if (ready <= 0) return ready;
        int n = (int)read(fd,buf+used,sizeof buf-used);
        if (n <= 0) return -1;
        used += n;
        while (used >= 3 && used >= 3+buf[2]) {
            int size = 3+buf[2];
            if (size >= 13 && buf[0]==4 && buf[1]==255 && buf[4]==150 && buf[5]==195 &&
                buf[6]==20 && buf[7]==event && buf[8]==16*(1+set) &&
                checksum(buf+4,size-5)==buf[size-1]) {
                memcpy(result,buf+11,size-12);
                return size-12;
            }
            used -= size;
            memmove(buf,buf+size,used);
        }
    }
    return -1;
}
