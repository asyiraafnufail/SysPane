#ifndef SYSPANE_CSMARTBRIDGE_H
#define SYSPANE_CSMARTBRIDGE_H

#include <stdint.h>
#include <stdbool.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef enum {
    CSmartStatusSupported = 0,
    CSmartStatusPermissionDenied = 1,
    CSmartStatusUnavailable = 2,
    CSmartStatusHeaderMissing = 3
} CSmartBridgeStatus;

typedef struct {
    CSmartBridgeStatus status;
    int32_t ioReturnCode;
    uint8_t criticalWarning;
    uint16_t temperatureKelvin;
    uint8_t availableSpare;
    uint8_t availableSpareThreshold;
    uint8_t percentageUsed;
    uint64_t dataUnitsReadLow;
    uint64_t dataUnitsReadHigh;
    uint64_t dataUnitsWrittenLow;
    uint64_t dataUnitsWrittenHigh;
    uint64_t powerCycles;
    uint64_t powerOnHours;
    uint64_t unsafeShutdowns;
    uint64_t mediaErrorsLow;
    uint64_t mediaErrorsHigh;
    uint64_t errorInfoLogEntries;
} CSmartNVMeReport;

CSmartNVMeReport csmart_read_nvme_smart(void);

typedef struct {
    bool isSupported;
    bool hasCPUTemp;
    double cpuTempCelsius;
    int32_t fanCount;
    int32_t fanRPMs[4];
} CSMCSensorsReport;

CSMCSensorsReport csmart_read_smc_sensors(void);

#ifdef __cplusplus
}
#endif

#endif /* SYSPANE_CSMARTBRIDGE_H */
