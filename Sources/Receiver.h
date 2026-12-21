#include <stdint.h>
int sonyOpen(void);
int sonyQuery(int fd, uint8_t event, int setting, uint8_t *result);
int sonyPresent(void);
int sonySetVolume(int fd, int level, uint8_t *current);
int sonySetFeature(int fd, uint8_t event, const uint8_t *payload, int count);
