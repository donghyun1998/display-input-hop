// 외장 모니터의 입력(VCP 0x60)을 DDC/CI 로 읽거나 바꾼다.
// 사용법: monitor-input list | monitor-input get | monitor-input set <0x0F|0x11|...>
#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/IOKitLib.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

typedef CFTypeRef IOAVServiceRef;
extern IOAVServiceRef IOAVServiceCreateWithService(CFAllocatorRef, io_service_t);
extern IOReturn IOAVServiceReadI2C(IOAVServiceRef, uint32_t, uint32_t, void *, uint32_t);
extern IOReturn IOAVServiceWriteI2C(IOAVServiceRef, uint32_t, uint32_t, void *, uint32_t);

enum { DDC_ADDRESS = 0x37, HOST_ADDRESS = 0x51, INPUT_SOURCE = 0x60, MAX_ATTEMPTS = 5 };

static IOAVServiceRef findExternalMonitor(void) {
  io_iterator_t iterator;
  if (IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("DCPAVServiceProxy"), &iterator)) return NULL;
  io_service_t entry;
  IOAVServiceRef found = NULL;
  while (!found && (entry = IOIteratorNext(iterator))) {
    CFTypeRef location = IORegistryEntryCreateCFProperty(entry, CFSTR("Location"), NULL, 0);
    if (location && CFEqual(location, CFSTR("External"))) found = IOAVServiceCreateWithService(NULL, entry);
    if (location) CFRelease(location);
    IOObjectRelease(entry);
  }
  IOObjectRelease(iterator);
  return found;
}

static IOReturn sendCommand(IOAVServiceRef monitor, const uint8_t *body, int length) {
  uint8_t packet[8];
  packet[0] = 0x80 | length;
  memcpy(packet + 1, body, length);
  uint8_t checksum = 0x6E ^ HOST_ADDRESS;
  for (int i = 0; i <= length; i++) checksum ^= packet[i];
  packet[length + 1] = checksum;
  return IOAVServiceWriteI2C(monitor, DDC_ADDRESS, HOST_ADDRESS, packet, length + 2);
}

// 못 읽으면 -1
static int readInput(IOAVServiceRef monitor) {
  const uint8_t request[] = {0x01, INPUT_SOURCE};
  for (int attempt = 0; attempt < MAX_ATTEMPTS; attempt++) {
    uint8_t reply[12] = {0};
    if (sendCommand(monitor, request, sizeof request) == kIOReturnSuccess) {
      usleep(60000);
      if (IOAVServiceReadI2C(monitor, DDC_ADDRESS, HOST_ADDRESS, reply, sizeof reply) == kIOReturnSuccess &&
          reply[2] == 0x02 && reply[3] == 0x00 && reply[4] == INPUT_SOURCE)
        return reply[9];
    }
    usleep(100000);
  }
  return -1;
}

// capabilities 문자열을 조각으로 나눠 읽는다. 끝까지 못 읽으면 0
static int readCapabilities(IOAVServiceRef monitor, char *out, int capacity) {
  int offset = 0, failures = 0;
  while (failures < MAX_ATTEMPTS) {
    const uint8_t request[] = {0xF3, offset >> 8, offset & 0xFF};
    uint8_t reply[38] = {0};
    IOReturn result = sendCommand(monitor, request, sizeof request);
    usleep(60000);
    if (result == kIOReturnSuccess) result = IOAVServiceReadI2C(monitor, DDC_ADDRESS, HOST_ADDRESS, reply, sizeof reply);
    usleep(40000);
    int length = (reply[1] & 0x7F) - 3;
    int isValid = result == kIOReturnSuccess && reply[2] == 0xE3 && ((reply[3] << 8) | reply[4]) == offset &&
                  length >= 0 && length <= 32;
    if (!isValid) {
      failures++;
      continue;
    }
    if (length == 0) {
      out[offset] = 0;
      return 1;
    }
    if (offset + length >= capacity) return 0;
    memcpy(out + offset, reply + 5, length);
    offset += length;
    failures = 0;
  }
  return 0;
}

// MCCS 표준에 있는 값만. USB-C 는 표준 값이 없어 제조사마다 다르다
static const char *getInputName(int input) {
  switch (input) {
    case 0x01: return "VGA 1";
    case 0x03: return "DVI 1";
    case 0x04: return "DVI 2";
    case 0x0F: return "DP 1";
    case 0x10: return "DP 2";
    case 0x11: return "HDMI 1";
    case 0x12: return "HDMI 2";
    default: return "vendor specific";
  }
}

static int listInputs(IOAVServiceRef monitor) {
  char capabilities[4096];
  if (!readCapabilities(monitor, capabilities, sizeof capabilities)) return fprintf(stderr, "no DDC reply\n"), 1;
  char *vcp = strstr(capabilities, "vcp(");
  char *cursor = vcp ? strstr(vcp, "60(") : NULL;
  if (!cursor) return fprintf(stderr, "monitor does not list its inputs\n"), 1;
  int current = readInput(monitor);
  cursor += 3;
  for (;;) {
    char *end;
    long input = strtol(cursor, &end, 16);
    if (end == cursor) break;
    printf("0x%02lX  %s%s\n", input, getInputName((int)input), input == current ? "  (current)" : "");
    cursor = end;
  }
  return 0;
}

int main(int argc, char **argv) {
  int isList = argc == 2 && !strcmp(argv[1], "list");
  int isGet = argc == 2 && !strcmp(argv[1], "get");
  int isSet = argc == 3 && !strcmp(argv[1], "set");
  if (!isList && !isGet && !isSet) return fprintf(stderr, "usage: monitor-input list | get | set <value>\n"), 2;

  IOAVServiceRef monitor = findExternalMonitor();
  if (!monitor) return fprintf(stderr, "external monitor not found\n"), 1;

  if (isList) return listInputs(monitor);

  if (isGet) {
    int input = readInput(monitor);
    if (input < 0) return fprintf(stderr, "no DDC reply\n"), 1;
    printf("0x%02X\n", input);
    return 0;
  }

  char *end;
  long input = strtol(argv[2], &end, 0);
  if (*end || input <= 0 || input > 0xFF) return fprintf(stderr, "invalid input value\n"), 2;
  const uint8_t request[] = {0x03, INPUT_SOURCE, 0x00, (uint8_t)input};
  IOReturn result = sendCommand(monitor, request, sizeof request);
  if (result != kIOReturnSuccess) return fprintf(stderr, "write failed: 0x%x\n", result), 1;
  return 0;
}
