import Foundation
import AppKit
import SwiftUI
import Combine
import SysPaneCore

enum NavigationTab: String, CaseIterable, Identifiable {
    case overview
    case cleaner
    case storage
    case battery
    case system

    var id: String { rawValue }

    var title: String {
        switch self {
        case .overview: return L10n.tr("nav.overview", fallback: "Overview")
        case .cleaner: return L10n.tr("nav.cleaner", fallback: "Cleaner")
        case .storage: return L10n.tr("nav.storage", fallback: "Storage & SSD")
        case .battery: return L10n.tr("nav.battery", fallback: "Battery")
        case .system: return L10n.tr("nav.system", fallback: "System & Startup")
        }
    }

    var systemImage: String {
        switch self {
        case .overview: return "square.grid.2x2"
        case .cleaner: return "trash"
        case .storage: return "internaldrive"
        case .battery: return "battery.100"
        case .system: return "cpu"
        }
    }

    var shortcutKey: KeyEquivalent {
        switch self {
        case .overview: return "1"
        case .cleaner: return "2"
        case .storage: return "3"
        case .battery: return "4"
        case .system: return "5"
        }
    }
}

struct CleanerSelectionSummary {
    let entries: [CacheEntry]
    let totalBytes: Int64
    let totalItems: Int
}

@MainActor
final class AppState: ObservableObject {
    @Published var selectedTab: NavigationTab = .overview {
        didSet {
            guard selectedTab != oldValue else { return }
            if selectedTab == .cleaner {
                stopPolling()
            } else if isWindowActive {
                pollInProcessMetrics()
                startPollingIfNeeded()
            }
        }
    }
    @Published var systemMetrics: SystemMetricsSnapshot?
    @Published var battery: BatteryInfo?
    @Published var storage: StorageOverview?
    @Published var launchAgents: [LaunchAgentItem] = []
    @Published var fdaStatus: FullDiskAccessStatus = .limited
    @Published var isTranslocated: Bool = TranslocationCheck.isCurrentAppTranslocated

    @Published var cacheEntries: [CacheEntry] = []
    @Published var selectedCacheIDs: Set<String> = []
    @Published var isScanning: Bool = false
    @Published var isMovingToTrash: Bool = false
    @Published var lastCleanupReport: CleanupReport?

    @Published var customExclusions: [String] = []
    @Published var isRefreshing: Bool = false
    @Published var showSettingsSheet: Bool = false

    @Published var isCheckingUpdates: Bool = false
    @Published var updateStatusText: String?
    @Published var updateReleaseURL: URL?
    @Published var actionFeedback: String?

    @Published var thermalSensors: ThermalSensorsInfo?
    @Published var healthHistory: [HealthHistoryPoint] = []
    @Published var largeFileTargetDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Downloads", isDirectory: true)
    @Published var largeFilePreset: LargeFileFilterPreset = .over500MB
    @Published var largeFiles: [LargeFileItem] = []
    @Published var isScanningLargeFiles: Bool = false
    @Published var showAuditLogSheet: Bool = false
    @Published var auditLogEntries: [AuditLogEntry] = []

    let exclusionStore = ExclusionStore()
    let auditLogService = AuditLogService()
    let healthHistoryService = HealthHistoryService()

    var appVersion: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "0.1.0"
    }

    var buildNumber: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String) ?? "1"
    }

    private var isWindowActive: Bool = true
    private var pollTimer: Timer?
    private var scanTask: Task<Void, Never>?
    private var refreshTask: Task<Void, Never>?
    private var trashTask: Task<Void, Never>?
    private var largeFileScanTask: Task<Void, Never>?

    init() {
        // Keep main-thread init ultra fast: only cheap in-process metrics, defer disk/TCC I/O to refreshAll().
        battery = BatteryService.readCurrentBattery()
        systemMetrics = SystemMetricsSnapshot(
            memory: SystemMetricsService.readMemoryInfo(),
            swap: SystemMetricsService.readSwapInfo(),
            thermal: SystemMetricsService.readThermalLevel(),
            spotlight: .unknown(L10n.tr("status.checking", fallback: "Checking...")),
            architecture: SystemMetricsService.cpuArchitecture,
            osVersion: SystemMetricsService.osVersionString,
            hardwareModel: SystemMetricsService.readHardwareModel()
        )
        refreshAll()
        startPollingIfNeeded()
    }

    deinit {
        pollTimer?.invalidate()
        scanTask?.cancel()
        refreshTask?.cancel()
        trashTask?.cancel()
        largeFileScanTask?.cancel()
    }

    func setWindowActive(_ active: Bool) {
        isWindowActive = active
        if active && selectedTab != .cleaner {
            pollInProcessMetrics()
            startPollingIfNeeded()
        } else {
            stopPolling()
        }
    }

    private func startPollingIfNeeded() {
        guard isWindowActive, selectedTab != .cleaner, pollTimer == nil else { return }
        let timer = Timer.scheduledTimer(withTimeInterval: 4.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.pollInProcessMetrics()
            }
        }
        timer.tolerance = 0.5
        pollTimer = timer
    }

    private func stopPolling() {
        pollTimer?.invalidate()
        pollTimer = nil
    }

    /// Lightweight, tab-aware in-process polling (zero subprocess spawning, diff-checked before publishing).
    private func pollInProcessMetrics() {
        guard isWindowActive, selectedTab != .cleaner else { return }

        if selectedTab == .overview || selectedTab == .battery {
            let latestBattery = BatteryService.readCurrentBattery()
            if latestBattery != battery {
                battery = latestBattery
            }
        }

        if selectedTab == .overview || selectedTab == .system {
            if let current = systemMetrics {
                let updatedMetrics = SystemMetricsSnapshot(
                    memory: SystemMetricsService.readMemoryInfo(),
                    swap: SystemMetricsService.readSwapInfo(),
                    thermal: SystemMetricsService.readThermalLevel(),
                    spotlight: current.spotlight,
                    architecture: current.architecture,
                    osVersion: current.osVersion,
                    hardwareModel: current.hardwareModel
                )
                if updatedMetrics != current {
                    systemMetrics = updatedMetrics
                }
            }
            let latestSensors = SMCService.readSensors()
            if latestSensors != thermalSensors {
                thermalSensors = latestSensors
            }
        }

        if selectedTab == .overview || selectedTab == .storage {
            if let currentStorage = storage {
                let apfs = StorageService.readAPFSStorage(
                    bootDiskIdentifier: currentStorage.apfs.bootDiskIdentifier,
                    bootDiskMediaName: currentStorage.apfs.bootDiskMediaName
                )
                if apfs != currentStorage.apfs {
                    storage = StorageOverview(
                        apfs: apfs,
                        smart: currentStorage.smart,
                        snapshots: currentStorage.snapshots,
                        bootCampVolumes: currentStorage.bootCampVolumes
                    )
                }
            }
        }
    }

    func refreshAll() {
        refreshTask?.cancel()
        isRefreshing = true
        let store = exclusionStore
        let history = healthHistoryService
        let needsInitialCatalog = cacheEntries.isEmpty && !isScanning

        refreshTask = Task.detached(priority: .utility) { [weak self] in
            async let metricsTask = SystemMetricsService.readSnapshot()
            async let storageTask = StorageService.loadOverview()
            async let agentsTask = LaunchAgentService.loadAll()

            let loadedExclusions = store.load()
            let bat = BatteryService.readCurrentBattery()
            let sensors = SMCService.readSensors()
            let fda = PermissionsChecker.checkFullDiskAccess()
            let translocated = TranslocationCheck.isCurrentAppTranslocated

            let (metrics, storageOverview, agents) = await (metricsTask, storageTask, agentsTask)
            let recordedHistory = (try? history.recordSnapshot(battery: bat, smart: storageOverview.smart)) ?? history.readPoints()

            let initialCatalog: [CacheEntry]? = needsInitialCatalog
                ? CacheCatalog.discover(
                    customExclusions: loadedExclusions,
                    bootCampVolumes: storageOverview.bootCampVolumes
                )
                : nil

            guard !Task.isCancelled else { return }
            await MainActor.run { [weak self] in
                guard let self = self else { return }
                self.customExclusions = loadedExclusions
                self.systemMetrics = metrics
                self.battery = bat
                self.thermalSensors = sensors
                self.storage = storageOverview
                self.healthHistory = recordedHistory
                self.launchAgents = agents
                self.fdaStatus = fda
                self.isTranslocated = translocated
                self.isRefreshing = false
                if let initialCatalog = initialCatalog, !self.isScanning && self.cacheEntries.isEmpty {
                    self.cacheEntries = initialCatalog
                }
            }
        }
    }

    func reloadCatalogPreview() {
        let exclusions = customExclusions
        let bootCamp = storage?.bootCampVolumes ?? []
        Task.detached(priority: .utility) { [weak self] in
            let entries = CacheCatalog.discover(
                customExclusions: exclusions,
                bootCampVolumes: bootCamp
            )
            guard !Task.isCancelled else { return }
            await MainActor.run { [weak self] in
                guard let self = self, !self.isScanning else { return }
                self.cacheEntries = entries
            }
        }
    }

    // MARK: Cleaner Actions

    var hasDiskAccessError: Bool {
        guard let s = storage else { return false }
        return s.apfs.totalBytes <= 0 || s.apfs.bootDiskIdentifier == "unknown"
    }

    func selectAllSafeCaches() {
        for entry in cacheEntries where entry.tier == .tier1Safe && entry.isSelectable {
            selectedCacheIDs.insert(entry.id)
        }
    }

    func clearSafeSelection() {
        for entry in cacheEntries where entry.tier == .tier1Safe {
            selectedCacheIDs.remove(entry.id)
        }
    }

    var cleanerSelectionSummary: CleanerSelectionSummary {
        var entries: [CacheEntry] = []
        var bytes: Int64 = 0
        var items = 0
        for entry in cacheEntries where selectedCacheIDs.contains(entry.id) && entry.isSelectable {
            entries.append(entry)
            bytes += entry.sizeBytes
            items += entry.itemCount
        }
        return CleanerSelectionSummary(entries: entries, totalBytes: bytes, totalItems: items)
    }

    func startScan() {
        guard !isScanning else { return }
        lastCleanupReport = nil
        selectedCacheIDs.removeAll()
        isScanning = true

        let exclusions = customExclusions
        let bootCamp = storage?.bootCampVolumes ?? []
        let runningApps = CacheCatalog.currentRunningApps()

        scanTask = Task.detached(priority: .utility) { [weak self] in
            let discovered = CacheCatalog.discover(
                customExclusions: exclusions,
                runningApps: runningApps,
                bootCampVolumes: bootCamp
            )
            let scanned = await CacheCleanerService.scan(entries: discovered)
            let wasCancelled = Task.isCancelled

            await MainActor.run { [weak self] in
                guard let self = self else { return }
                self.cacheEntries = scanned
                self.isScanning = false
                if !wasCancelled {
                    self.selectedCacheIDs = []
                }
            }
        }
    }

    func cancelScan() {
        scanTask?.cancel()
        isScanning = false
    }

    func toggleSelection(for entry: CacheEntry) {
        guard entry.isSelectable else { return }
        if selectedCacheIDs.contains(entry.id) {
            selectedCacheIDs.remove(entry.id)
        } else {
            selectedCacheIDs.insert(entry.id)
        }
    }

    func moveSelectedToTrash() {
        let targets = cleanerSelectionSummary.entries
        guard !targets.isEmpty, !isMovingToTrash else { return }
        isMovingToTrash = true
        let exclusions = customExclusions
        let auditLog = auditLogService
        let bootCamp = storage?.bootCampVolumes ?? []
        let runningApps = CacheCatalog.currentRunningApps()

        trashTask?.cancel()
        trashTask = Task.detached(priority: .utility) { [weak self] in
            let report = await CacheCleanerService.moveSelectedToTrash(
                entries: targets,
                customExclusions: exclusions,
                auditLog: auditLog
            )
            let updatedEntries = await CacheCleanerService.scan(
                entries: CacheCatalog.discover(
                    customExclusions: exclusions,
                    runningApps: runningApps,
                    bootCampVolumes: bootCamp
                )
            )

            await MainActor.run { [weak self] in
                guard let self = self else { return }
                self.lastCleanupReport = report
                self.selectedCacheIDs.removeAll()
                self.cacheEntries = updatedEntries
                self.isMovingToTrash = false
                if let currentStorage = self.storage {
                    let apfs = StorageService.readAPFSStorage(
                        bootDiskIdentifier: currentStorage.apfs.bootDiskIdentifier,
                        bootDiskMediaName: currentStorage.apfs.bootDiskMediaName
                    )
                    self.storage = StorageOverview(
                        apfs: apfs,
                        smart: currentStorage.smart,
                        snapshots: currentStorage.snapshots,
                        bootCampVolumes: currentStorage.bootCampVolumes
                    )
                }
            }
        }
    }

    func addExclusion(path: String) {
        do {
            customExclusions = try exclusionStore.add(path)
            reloadCatalogPreview()
        } catch {
            actionFeedback = L10n.fmt("feedback.exclusion_save_failed_format", fallback: "Failed to save exclusion: %@", error.localizedDescription)
        }
    }

    func removeExclusion(path: String) {
        do {
            customExclusions = try exclusionStore.remove(path)
            reloadCatalogPreview()
        } catch {
            actionFeedback = L10n.fmt("feedback.exclusion_remove_failed_format", fallback: "Failed to remove exclusion: %@", error.localizedDescription)
        }
    }

    func openAuditLogFolder() {
        let dir = auditLogService.logDirectoryURL
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        NSWorkspace.shared.open(dir)
    }

    func openAuditLogSheet() {
        let log = auditLogService
        Task.detached(priority: .utility) { [weak self] in
            let entries = log.readEntries()
            await MainActor.run { [weak self] in
                self?.auditLogEntries = entries
                self?.showAuditLogSheet = true
            }
        }
    }

    // MARK: Large & Old Files Actions

    func startLargeFileScan() {
        largeFileScanTask?.cancel()
        isScanningLargeFiles = true
        let dir = largeFileTargetDirectory
        let preset = largeFilePreset
        let exclusions = customExclusions

        largeFileScanTask = Task.detached(priority: .utility) { [weak self] in
            let items = LargeFileFinderService.scan(
                directory: dir,
                preset: preset,
                customExclusions: exclusions
            )
            guard !Task.isCancelled else { return }
            await MainActor.run { [weak self] in
                self?.largeFiles = items
                self?.isScanningLargeFiles = false
            }
        }
    }

    func cancelLargeFileScan() {
        largeFileScanTask?.cancel()
        isScanningLargeFiles = false
    }

    func trashLargeFile(_ item: LargeFileItem) {
        let exclusions = customExclusions
        let auditLog = auditLogService
        Task.detached(priority: .utility) { [weak self] in
            let report = LargeFileFinderService.moveToTrash(
                item: item,
                customExclusions: exclusions,
                auditLog: auditLog
            )
            await MainActor.run { [weak self] in
                guard let self = self else { return }
                if report.movedCount > 0 {
                    self.largeFiles.removeAll { $0.id == item.id }
                    self.actionFeedback = L10n.fmt(
                        "cleaner.report_format",
                        fallback: "Moved %d items (%@) to Trash · %d skipped",
                        report.movedCount,
                        ByteFormatter.formatDisk(report.movedBytes),
                        report.skipped.count
                    )
                } else if let reason = report.skipped.first?.reason {
                    self.actionFeedback = reason
                }
            }
        }
    }

    func exportDiagnosticReport(to url: URL) {
        let ctx = DiagnosticContext(
            appVersion: appVersion,
            buildNumber: buildNumber,
            macOSVersion: systemMetrics?.osVersion ?? SystemMetricsService.osVersionString,
            architecture: systemMetrics?.architecture ?? SystemMetricsService.cpuArchitecture,
            hardwareModel: systemMetrics?.hardwareModel ?? SystemMetricsService.readHardwareModel(),
            pageSizeBytes: systemMetrics?.memory.pageSize ?? 0,
            fdaStatus: fdaStatus,
            isTranslocated: isTranslocated,
            smartSource: storage?.smart.source ?? .unavailable,
            smartBridgeStatus: storage?.smart.nativeBridgeStatus,
            hasBattery: battery != nil
        )
        let content = DiagnosticExporter.formatMarkdownReport(
            context: ctx,
            storage: storage,
            battery: battery,
            metrics: systemMetrics,
            sensors: thermalSensors,
            launchAgentCount: launchAgents.count
        )
        do {
            try Data(content.utf8).write(to: url, options: .atomic)
            actionFeedback = L10n.tr("feedback.report_exported", fallback: "Diagnostic report exported.")
        } catch {
            actionFeedback = L10n.fmt("feedback.report_export_failed_format", fallback: "Failed to export report: %@", error.localizedDescription)
        }
    }

    // MARK: System & Support Actions

    func flushDNSCache() {
        switch PermissionsChecker.flushDNSCache() {
        case .success:
            actionFeedback = L10n.tr("feedback.dns_flushed", fallback: "DNS cache flushed.")
        case .failure(let error):
            actionFeedback = L10n.fmt("feedback.dns_failed_format", fallback: "DNS flush cancelled or failed: %@", error.localizedDescription)
        }
    }

    func restartFinder() {
        Task {
            let ok = await PermissionsChecker.restartFinder()
            actionFeedback = ok
                ? L10n.tr("feedback.finder_restarted", fallback: "Finder restarted.")
                : L10n.tr("feedback.finder_failed", fallback: "Failed to restart Finder.")
        }
    }

    func copyDiagnosticInfo() {
        let ctx = DiagnosticContext(
            appVersion: appVersion,
            buildNumber: buildNumber,
            macOSVersion: systemMetrics?.osVersion ?? SystemMetricsService.osVersionString,
            architecture: systemMetrics?.architecture ?? SystemMetricsService.cpuArchitecture,
            hardwareModel: systemMetrics?.hardwareModel ?? SystemMetricsService.readHardwareModel(),
            pageSizeBytes: systemMetrics?.memory.pageSize ?? 0,
            fdaStatus: fdaStatus,
            isTranslocated: isTranslocated,
            smartSource: storage?.smart.source ?? .unavailable,
            smartBridgeStatus: storage?.smart.nativeBridgeStatus,
            hasBattery: battery != nil
        )
        DiagnosticExporter.copyToPasteboard(DiagnosticExporter.formatPlainText(ctx))
        actionFeedback = L10n.tr("feedback.diagnostic_copied", fallback: "Diagnostic summary copied to clipboard.")
    }

    func checkForUpdates() {
        guard !isCheckingUpdates else { return }
        isCheckingUpdates = true
        updateStatusText = L10n.tr("update.checking", fallback: "Checking...")
        updateReleaseURL = nil
        let version = appVersion

        Task {
            let result = await UpdateCheckService.checkForUpdates(currentVersion: version)
            isCheckingUpdates = false
            switch result {
            case .upToDate(let current):
                updateStatusText = L10n.fmt("update.up_to_date_format", fallback: "Up to date (v%@).", current)
            case .updateAvailable(let release):
                updateStatusText = L10n.fmt("update.available_format", fallback: "Update available: %@", release.tagName)
                updateReleaseURL = release.htmlURL
            case .failed(let message):
                updateStatusText = L10n.fmt("update.failed_format", fallback: "Update check failed: %@", message)
            }
        }
    }
}
