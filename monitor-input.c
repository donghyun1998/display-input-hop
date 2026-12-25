// 외장 모니터의 입력을 DDC/CI 로 읽거나 바꾼다.
// 사용법: monitor-input list | monitor-input get | monitor-input set <0x0F|0x11|...>

#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/IOKitLib.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

// Apple 이 헤더로 공개하지 않은 API 라 직접 선언한다
typedef CFTypeRef IOAVServiceRef;
extern IOAVServiceRef IOAVServiceCreateWithService(CFAllocatorRef allocator, io_service_t service);
extern IOReturn IOAVServiceReadI2C(IOAVServiceRef service, uint32_t chip, uint32_t offset, void *buffer, uint32_t size);
extern IOReturn IOAVServiceWriteI2C(IOAVServiceRef service, uint32_t chip, uint32_t offset, void *buffer, uint32_t size);

enum { EXIT_USAGE = 2 };
enum { MONITOR_CHIP = 0x37, HOST_ADDRESS = 0x51, MONITOR_WRITE_ADDRESS = 0x6E };
enum { GET_VCP = 0x01, GET_VCP_REPLY = 0x02, SET_VCP = 0x03, GET_CAPABILITIES = 0xF3, CAPABILITIES_REPLY = 0xE3 };
enum { VCP_INPUT_SOURCE = 0x60 };

enum { MAX_ATTEMPTS = 5, MAX_REQUEST_BODY = 4, MAX_CAPABILITIES_CHUNK = 32 };
enum { REPLY_DELAY_US = 60000, NEXT_REQUEST_DELAY_US = 40000 }; // 모니터가 답을 준비하고 다음 요청을 받을 시간
enum { INPUT_UNREADABLE = -1 };

static int fail(int exitCode, const char *message) {
  fprintf(stderr, "%s\n", message);
  return exitCode;
}

static IOAVServiceRef findExternalMonitor(void) {
  io_iterator_t iterator;
  if (IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("DCPAVServiceProxy"), &iterator)) return NULL;

  IOAVServiceRef monitor = NULL;
  io_service_t service;
  while (!monitor && (service = IOIteratorNext(iterator))) {
    CFTypeRef location = IORegistryEntryCreateCFProperty(service, CFSTR("Location"), NULL, 0);
    if (location && CFEqual(location, CFSTR("External"))) monitor = IOAVServiceCreateWithService(NULL, service);
    if (location) CFRelease(location);
    IOObjectRelease(service);
  }
  IOObjectRelease(iterator);
  return monitor;
}

// 패킷: 길이(최상위 비트는 항상 1), 본문, 체크섬(주소까지 모두 XOR)
static bool sendRequest(IOAVServiceRef monitor, const uint8_t *body, uint8_t bodySize) {
  uint8_t packet[MAX_REQUEST_BODY + 2];
  packet[0] = 0x80 | bodySize;
  memcpy(packet + 1, body, bodySize);

  uint8_t checksum = MONITOR_WRITE_ADDRESS ^ HOST_ADDRESS;
  for (int i = 0; i <= bodySize; i++) checksum ^= packet[i];
  packet[bodySize + 1] = checksum;

  return IOAVServiceWriteI2C(monitor, MONITOR_CHIP, HOST_ADDRESS, packet, bodySize + 2) == kIOReturnSuccess;
}

static bool requestReply(IOAVServiceRef monitor, const uint8_t *body, uint8_t bodySize, uint8_t *reply, uint32_t replySize) {
  if (!sendRequest(monitor, body, bodySize)) return false;
  usleep(REPLY_DELAY_US);
  return IOAVServiceReadI2C(monitor, MONITOR_CHIP, HOST_ADDRESS, reply, replySize) == kIOReturnSuccess;
}

static int readInput(IOAVServiceRef monitor) {
  // 답: 주소, 길이, 종류, 결과(0 이면 성공), VCP 코드, 타입, 최댓값 2바이트, 현재값 2바이트, 체크섬
  enum { REPLY_TYPE = 2, REPLY_RESULT = 3, REPLY_VCP = 4, REPLY_CURRENT_LOW = 9, REPLY_SIZE = 12 };
  const uint8_t request[] = {GET_VCP, VCP_INPUT_SOURCE};

  for (int attempt = 0; attempt < MAX_ATTEMPTS; attempt++) {
    uint8_t reply[REPLY_SIZE] = {0};
    bool isValid = requestReply(monitor, request, sizeof request, reply, sizeof reply) &&
                   reply[REPLY_TYPE] == GET_VCP_REPLY && reply[REPLY_RESULT] == 0 &&
                   reply[REPLY_VCP] == VCP_INPUT_SOURCE;
    if (isValid) return reply[REPLY_CURRENT_LOW];
    usleep(NEXT_REQUEST_DELAY_US);
  }
  return INPUT_UNREADABLE;
}

// 모니터는 긴 문자열을 조각으로 나눠 보내고, 빈 조각으로 끝을 알린다
static bool readCapabilities(IOAVServiceRef monitor, char *capabilities, size_t capacity) {
  // 답: 주소, 길이, 종류, 위치 2바이트, 조각, 체크섬
  enum { REPLY_LENGTH = 1, REPLY_TYPE = 2, REPLY_OFFSET = 3, REPLY_CHUNK = 5, REPLY_SIZE = REPLY_CHUNK + MAX_CAPABILITIES_CHUNK + 1 };
  size_t offset = 0;
  int failedAttempts = 0;

  while (failedAttempts < MAX_ATTEMPTS) {
    const uint8_t request[] = {GET_CAPABILITIES, offset >> 8, offset & 0xFF};
    uint8_t reply[REPLY_SIZE] = {0};
    bool isReceived = requestReply(monitor, request, sizeof request, reply, sizeof reply);
    usleep(NEXT_REQUEST_DELAY_US);

    size_t replyOffset = (reply[REPLY_OFFSET] << 8) | reply[REPLY_OFFSET + 1];
    int chunkSize = (reply[REPLY_LENGTH] & 0x7F) - 3; // 길이에는 종류와 위치 3바이트가 들어 있다
    bool isValid = isReceived && reply[REPLY_TYPE] == CAPABILITIES_REPLY && replyOffset == offset &&
                   chunkSize >= 0 && chunkSize <= MAX_CAPABILITIES_CHUNK;
    if (!isValid) {
      failedAttempts++;
      continue;
    }
    if (offset + chunkSize >= capacity) return false;
    if (chunkSize == 0) {
      capabilities[offset] = '\0';
      return true;
    }
    memcpy(capabilities + offset, reply + REPLY_CHUNK, chunkSize);
    offset += chunkSize;
    failedAttempts = 0;
  }
  return false;
}

// MCCS 표준에 있는 값만 안다. USB-C 는 표준 값이 없어 제조사마다 다르다
static const char *getInputName(long input) {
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

// capabilities 예: "(prot(monitor)...vcp(02 04 60( 1B 0F 11 12) 62(0080)...))"
static const char *findInputCodes(const char *capabilities) {
  const char *vcpSection = strstr(capabilities, "vcp(");
  const char *inputSection = vcpSection ? strstr(vcpSection, "60(") : NULL;
  return inputSection ? inputSection + strlen("60(") : NULL;
}

static int printInputList(IOAVServiceRef monitor) {
  char capabilities[4096];
  if (!readCapabilities(monitor, capabilities, sizeof capabilities)) return fail(EXIT_FAILURE, "no DDC reply");

  const char *codes = findInputCodes(capabilities);
  if (!codes) return fail(EXIT_FAILURE, "monitor does not list its inputs");

  int currentInput = readInput(monitor);
  char *next;
  for (long input = strtol(codes, &next, 16); next != codes; input = strtol(codes, &next, 16)) {
    printf("0x%02lX  %s%s\n", input, getInputName(input), input == currentInput ? "  (current)" : "");
    codes = next;
  }
  return EXIT_SUCCESS;
}

static int printCurrentInput(IOAVServiceRef monitor) {
  int input = readInput(monitor);
  if (input == INPUT_UNREADABLE) return fail(EXIT_FAILURE, "no DDC reply");
  printf("0x%02X\n", input);
  return EXIT_SUCCESS;
}

static int setInput(IOAVServiceRef monitor, const char *inputText) {
  char *end;
  long input = strtol(inputText, &end, 0);
  bool isInputCode = end != inputText && *end == '\0' && input > 0 && input <= 0xFF;
  if (!isInputCode) return fail(EXIT_USAGE, "invalid input value");

  const uint8_t request[] = {SET_VCP, VCP_INPUT_SOURCE, 0x00, input};
  if (!sendRequest(monitor, request, sizeof request)) return fail(EXIT_FAILURE, "cannot send DDC request");
  return EXIT_SUCCESS;
}

int main(int argc, char **argv) {
  const char *command = argc > 1 ? argv[1] : "";
  bool isList = argc == 2 && strcmp(command, "list") == 0;
  bool isGet = argc == 2 && strcmp(command, "get") == 0;
  bool isSet = argc == 3 && strcmp(command, "set") == 0;
  if (!isList && !isGet && !isSet) return fail(EXIT_USAGE, "usage: monitor-input list | get | set <value>");

  IOAVServiceRef monitor = findExternalMonitor();
  if (!monitor) return fail(EXIT_FAILURE, "external monitor not found");

  if (isList) return printInputList(monitor);
  if (isGet) return printCurrentInput(monitor);
  return setInput(monitor, argv[2]);
}
