#include "CSmartBridge.h"
#include <string.h>

#if defined(__APPLE__)
#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/IOKitLib.h>

#define SMC_KERNEL_INDEX_SMC 2
#define SMC_CMD_READ_BYTES   5
#define SMC_CMD_READ_KEYINFO 9

typedef struct {
    uint8_t  major;
    uint8_t  minor;
    uint8_t  build;
    uint8_t  reserved[1];
    uint16_t release;
} SMCKeyData_vers_t;

typedef struct {
    uint16_t version;
    uint16_t length;
    uint32_t cpuPLimit;
    uint32_t gpuPLimit;
    uint32_t memPLimit;
} SMCKeyData_pLimitData_t;

typedef struct {
    uint32_t dataSize;
    uint32_t dataType;
    uint8_t  dataAttributes;
} SMCKeyData_keyInfo_t;

typedef struct {
    uint32_t                key;
    SMCKeyData_vers_t       vers;
    SMCKeyData_pLimitData_t pLimitData;
    SMCKeyData_keyInfo_t    keyInfo;
    uint8_t                 result;
    uint8_t                 status;
    uint8_t                 data8;
    uint32_t                data32;
    uint8_t                 bytes[32];
} SMCKeyData_t;

typedef struct {
    uint32_t dataSize;
    uint32_t dataType;
    uint8_t  bytes[32];
} SMCVal_t;

static uint32_t smc_str_to_key(const char *str) {
    return ((uint32_t)(uint8_t)str[0] << 24)
         | ((uint32_t)(uint8_t)str[1] << 16)
         | ((uint32_t)(uint8_t)str[2] << 8)
         | ((uint32_t)(uint8_t)str[3]);
}

static bool smc_read_key(io_connect_t conn, const char *keyStr, SMCVal_t *outVal) {
    memset(outVal, 0, sizeof(*outVal));
    SMCKeyData_t input;
    SMCKeyData_t output;
    memset(&input, 0, sizeof(input));
    memset(&output, 0, sizeof(output));

    input.key = smc_str_to_key(keyStr);
    input.data8 = SMC_CMD_READ_KEYINFO;

    size_t outputSize = sizeof(output);
    kern_return_t kr = IOConnectCallStructMethod(
        conn,
        SMC_KERNEL_INDEX_SMC,
        &input,
        sizeof(input),
        &output,
        &outputSize
    );
    if (kr != kIOReturnSuccess || output.keyInfo.dataSize == 0 || output.keyInfo.dataSize > 32) {
        return false;
    }

    outVal->dataSize = output.keyInfo.dataSize;
    outVal->dataType = output.keyInfo.dataType;

    input.keyInfo.dataSize = output.keyInfo.dataSize;
    input.data8 = SMC_CMD_READ_BYTES;
    memset(&output, 0, sizeof(output));
    outputSize = sizeof(output);

    kr = IOConnectCallStructMethod(
        conn,
        SMC_KERNEL_INDEX_SMC,
        &input,
        sizeof(input),
        &output,
        &outputSize
    );
    if (kr != kIOReturnSuccess) {
        return false;
    }

    memcpy(outVal->bytes, output.bytes, outVal->dataSize);
    return true;
}

static bool smc_decode_value(const SMCVal_t *val, double *outNumber) {
    uint32_t typeSP78 = smc_str_to_key("sp78");
    uint32_t typeFPE2 = smc_str_to_key("fpe2");
    uint32_t typeFLT  = smc_str_to_key("flt ");
    uint32_t typeUI8  = smc_str_to_key("ui8 ");
    uint32_t typeUI16 = smc_str_to_key("ui16");

    if (val->dataType == typeSP78 && val->dataSize >= 2) {
        int16_t raw = (int16_t)(((uint16_t)val->bytes[0] << 8) | (uint16_t)val->bytes[1]);
        *outNumber = (double)raw / 256.0;
        return true;
    }
    if (val->dataType == typeFPE2 && val->dataSize >= 2) {
        uint16_t raw = (uint16_t)(((uint16_t)val->bytes[0] << 8) | (uint16_t)val->bytes[1]);
        *outNumber = (double)raw / 4.0;
        return true;
    }
    if (val->dataType == typeFLT && val->dataSize >= 4) {
        float f = 0.0f;
        memcpy(&f, val->bytes, sizeof(float));
        *outNumber = (double)f;
        return true;
    }
    if (val->dataType == typeUI8 && val->dataSize >= 1) {
        *outNumber = (double)val->bytes[0];
        return true;
    }
    if (val->dataType == typeUI16 && val->dataSize >= 2) {
        uint16_t raw = (uint16_t)(((uint16_t)val->bytes[0] << 8) | (uint16_t)val->bytes[1]);
        *outNumber = (double)raw;
        return true;
    }
    return false;
}
#endif

CSMCSensorsReport csmart_read_smc_sensors(void) {
    CSMCSensorsReport report;
    memset(&report, 0, sizeof(report));

#if !defined(__APPLE__)
    return report;
#else
    CFMutableDictionaryRef matching = IOServiceMatching("AppleSMC");
    if (!matching) {
        return report;
    }

    io_service_t service = IOServiceGetMatchingService(kIOMainPortDefault, matching);
    if (service == IO_OBJECT_NULL) {
        return report;
    }

    io_connect_t conn = IO_OBJECT_NULL;
    kern_return_t kr = IOServiceOpen(service, mach_task_self(), 0, &conn);
    IOObjectRelease(service);
    if (kr != kIOReturnSuccess || conn == IO_OBJECT_NULL) {
        return report;
    }

    report.isSupported = true;

    const char *tempKeys[] = {
        "TC0P", "TC0D", "TC0E", "TC0F", "TC0C",
        "Tp09", "Tp01", "Tp05", "Tp0D", "Tp0H", "Tp0L", "Tp0P", "Tp0X", "Tp0b"
    };
    const size_t tempKeyCount = sizeof(tempKeys) / sizeof(tempKeys[0]);
    for (size_t i = 0; i < tempKeyCount; i++) {
        SMCVal_t val;
        double temp = 0.0;
        if (smc_read_key(conn, tempKeys[i], &val) && smc_decode_value(&val, &temp)) {
            if (temp >= 10.0 && temp <= 120.0) {
                report.hasCPUTemp = true;
                report.cpuTempCelsius = temp;
                break;
            }
        }
    }

    SMCVal_t fnumVal;
    double fnumDouble = 0.0;
    int32_t fanCount = 0;
    if (smc_read_key(conn, "FNum", &fnumVal) && smc_decode_value(&fnumVal, &fnumDouble)) {
        fanCount = (int32_t)fnumDouble;
        if (fanCount < 0) fanCount = 0;
        if (fanCount > 4) fanCount = 4;
    }

    const char *fanKeys[4] = { "F0Ac", "F1Ac", "F2Ac", "F3Ac" };
    int32_t validFans = 0;
    for (int32_t i = 0; i < fanCount; i++) {
        SMCVal_t fanVal;
        double rpm = 0.0;
        if (smc_read_key(conn, fanKeys[i], &fanVal) && smc_decode_value(&fanVal, &rpm)) {
            if (rpm >= 0.0 && rpm <= 10000.0) {
                report.fanRPMs[validFans++] = (int32_t)(rpm + 0.5);
            }
        }
    }
    report.fanCount = validFans;

    IOServiceClose(conn);
    return report;
#endif
}
