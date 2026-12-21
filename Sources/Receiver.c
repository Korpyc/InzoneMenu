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

// MDR GET or SET. Command type is independent of the payload length.
static int exchange(int fd, uint8_t event, const uint8_t *payload, int count, uint8_t *result) {
    int set = count > 0;
    uint8_t request[16] = {1,0,252,8+count,150,195,65,event,1+set,1,0};
    if (set) memcpy(request+11,payload,count);
    request[11+count] = checksum(request+4,7+count);
    if (tcflush(fd,TCIFLUSH) || write(fd,request,12+count) != 12+count) return -1;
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

int sonyQuery(int fd, uint8_t event, int setting, uint8_t *result) {
    if (setting >= 0 && event != 34 && event != 129) return -1;
    uint8_t value = (uint8_t)setting;
    return exchange(fd,event,&value,setting >= 0 ? 1 : 0,result);
}

int sonySetVolume(int fd, int level, uint8_t *current) {
    if (level < 0 || level > 30 || current[0] > 1 || current[1] > 30) return -1;
    uint8_t payload[] = {current[0], (uint8_t)level, current[2]};
    uint8_t reply[256];
    int n = exchange(fd,33,payload,3,reply);
    if (n == 3) memcpy(current,reply,3);
    return n;
}

// Dedicated allowlist for the headset's multi-byte settings. Never write
// identification, microphone state or unsupported fields.
int sonySetFeature(int fd, uint8_t event, const uint8_t *p, int count) {
    if (!p) return -1;
    switch (event) {
        case 35: if (count != 2 || p[0] > 10) return -1; break;
        case 65: if (count != 4 || p[0] > 2 || p[1] < 1 || p[1] > 20 || p[3] > 1) return -1; break;
        case 66: if (count != 3 || p[0] > 1 || p[1] > 1 || p[2] > 1 || p[0]+p[1]+p[2] < 2) return -1; break;
        case 67: if (count != 1 || p[0] > 3) return -1; break;
        case 130: if (count != 1 || p[0] > 1) return -1; break;
        default: return -1;
    }
    uint8_t reply[256];
    return exchange(fd,event,p,count,reply);
}
