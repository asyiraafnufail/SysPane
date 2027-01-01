#include "CSmartBridge.h"
#include <string.h>

#if defined(__APPLE__)
#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/IOKitLib.h>
#include <IOKit/IOCFPlugIn.h>

#if __has_include(<IOKit/storage/nvme/NVMeSMARTLib.h>)
#include <IOKit/storage/nvme/NVMeSMARTLib.h>
#define SYSPANE_HAS_NVME_SMART_HEADER 1
#elif __has_include(<IOKit/storage/nvme/NVMeSMARTLibExternal.h>)
#include <IOKit/storage/nvme/NVMeSMARTLibExternal.h>
#define SYSPANE_HAS_NVME_SMART_HEADER 1
#else
#define SYSPANE_HAS_NVME_SMART_HEADER 0
#endif
#else
#define SYSPANE_HAS_NVME_SMART_HEADER 0
#endif

CSmartNVMeReport csmart_read_nvme_smart(void) {
    CSmartNVMeReport report;
    memset(&report, 0, sizeof(report));
    report.status = CSmartStatusUnavailable;
    report.ioReturnCode = 0;

#if !SYSPANE_HAS_NVME_SMART_HEADER
    report.status = CSmartStatusHeaderMissing;
    return report;
#else
    CFMutableDictionaryRef matching = IOServiceMatching("IONVMeBlockStorageDevice");
    if (!matching) {
        report.status = CSmartStatusUnavailable;
        return report;
    }

    io_iterator_t iter = IO_OBJECT_NULL;
    kern_return_t kr = IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iter);
    if (kr != KERN_SUCCESS) {
        report.status = CSmartStatusUnavailable;
        report.ioReturnCode = (int32_t)kr;
        return report;
    }

    io_service_t service = IO_OBJECT_NULL;
    while ((service = IOIteratorNext(iter)) != IO_OBJECT_NULL) {
        IOCFPlugInInterface **plugInInterface = NULL;
        SInt32 score = 0;
        IOReturn ir = IOCreatePlugInInterfaceForService(
            service,
            kIONVMeSMARTUserClientTypeID,
            kIOCFPlugInInterfaceID,
            &plugInInterface,
            &score
        );
        report.ioReturnCode = (int32_t)ir;

        if (ir == kIOReturnSuccess && plugInInterface != NULL) {
            IONVMeSMARTInterface **smartInterface = NULL;
            HRESULT hr = (*plugInInterface)->QueryInterface(
                plugInInterface,
                CFUUIDGetUUIDBytes(kIONVMeSMARTInterfaceID),
                (LPVOID *)&smartInterface
            );

            if (hr == S_OK && smartInterface != NULL) {
                NVMeSMARTData smartData;
                memset(&smartData, 0, sizeof(smartData));

                IOReturn readResult = (*smartInterface)->SMARTReadData(smartInterface, &smartData);
                report.ioReturnCode = (int32_t)readResult;

                if (readResult == kIOReturnSuccess) {
                    report.status = CSmartStatusSupported;
                    report.criticalWarning = smartData.CRITICAL_WARNING;
                    report.temperatureKelvin = smartData.TEMPERATURE;
                    report.availableSpare = smartData.AVAILABLE_SPARE;
                    report.availableSpareThreshold = smartData.AVAILABLE_SPARE_THRESHOLD;
                    report.percentageUsed = smartData.PERCENTAGE_USED;
                    report.dataUnitsReadLow = smartData.DATA_UNITS_READ[0];
                    report.dataUnitsReadHigh = smartData.DATA_UNITS_READ[1];
                    report.dataUnitsWrittenLow = smartData.DATA_UNITS_WRITTEN[0];
                    report.dataUnitsWrittenHigh = smartData.DATA_UNITS_WRITTEN[1];
                    report.powerCycles = smartData.POWER_CYCLES[0];
                    report.powerOnHours = smartData.POWER_ON_HOURS[0];
                    report.unsafeShutdowns = smartData.UNSAFE_SHUTDOWNS[0];
                    report.mediaErrorsLow = smartData.MEDIA_ERRORS[0];
                    report.mediaErrorsHigh = smartData.MEDIA_ERRORS[1];
                    report.errorInfoLogEntries = smartData.NUM_ERROR_INFO_LOG_ENTRIES[0];

                    (*smartInterface)->Release(smartInterface);
                    IODestroyPlugInInterface(plugInInterface);
                    IOObjectRelease(service);
                    IOObjectRelease(iter);
                    return report;
                } else if (readResult == kIOReturnNotPrivileged || readResult == kIOReturnNotPermitted) {
                    report.status = CSmartStatusPermissionDenied;
                } else {
                    report.status = CSmartStatusUnavailable;
                }

                (*smartInterface)->Release(smartInterface);
            }

            IODestroyPlugInInterface(plugInInterface);
        } else if (ir == kIOReturnNotPrivileged || ir == kIOReturnNotPermitted) {
            report.status = CSmartStatusPermissionDenied;
        }

        IOObjectRelease(service);
    }

    IOObjectRelease(iter);
    return report;
#endif
}
