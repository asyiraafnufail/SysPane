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

@MainActor
final class AppState: ObservableObject {
    @Published var selectedTab: NavigationTab = .overview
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

    let exclusionStore = ExclusionStore()
    let auditLogService = AuditLogService()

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

    init() {
        customExclusions = exclusionStore.load()
        fdaStatus = PermissionsChecker.checkFullDiskAccess()
        battery = BatteryService.readCurrentBattery()
        // Populate immediate in-process metrics so first frame has real numbers.
        systemMetrics = SystemMetricsSnapshot(
            memory: SystemMetricsService.readMemoryInfo(),
            swap: SystemMetricsService.readSwapInfo(),
            thermal: SystemMetricsService.readThermalLevel(),
            spotlight: .unknown(L10n.tr("status.checking", fallback: "Checking...")),
            architecture: SystemMetricsService.cpuArchitecture,
            osVersion: SystemMetricsService.osVersionString,
            hardwareModel: SystemMetricsService.readHardwareModel()
        )
        loadCatalogPreview()
        refreshAll()
        startPollingIfNeeded()
    }

    deinit {
        pollTimer?.invalidate()
        scanTask?.cancel()
        refreshTask?.cancel()
    }

    func setWindowActive(_ active: Bool) {
        isWindowActive = active
        if active {
            pollInProcessMetrics()
            startPollingIfNeeded()
        } else {
            stopPolling()
        }
    }

    private func startPollingIfNeeded() {
        guard isWindowActive, pollTimer == nil else { return }
        pollTimer = Timer.scheduledTimer(withTimeInterval: 4.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.pollInProcessMetrics()
            }
        }
    }

    private func stopPolling() {
        pollTimer?.invalidate()
        pollTimer = nil
    }

    /// Lightweight in-process polling (zero subprocess spawning).
    private func pollInProcessMetrics() {
        guard isWindowActive else { return }
        battery = BatteryService.readCurrentBattery()
        if let current = systemMetrics {
            systemMetrics = SystemMetricsSnapshot(
                memory: SystemMetricsService.readMemoryInfo(),
                swap: SystemMetricsService.readSwapInfo(),
                thermal: SystemMetricsService.readThermalLevel(),
                spotlight: current.spotlight,
                architecture: current.architecture,
                osVersion: current.osVersion,
                hardwareModel: current.hardwareModel
            )
        }
        if let currentStorage = storage {
            let apfs = StorageService.readAPFSStorage(
                bootDiskIdentifier: currentStorage.apfs.bootDiskIdentifier,
                bootDiskMediaName: currentStorage.apfs.bootDiskMediaName
            )
            storage = StorageOverview(
                apfs: apfs,
                smart: currentStorage.smart,
                snapshots: currentStorage.snapshots,
                bootCampVolumes: currentStorage.bootCampVolumes
            )
        }
    }

    func refreshAll() {
        refreshTask?.cancel()
        isRefreshing = true
        refreshTask = Task.detached(priority: .utility) { [weak self] in
            let metrics = await SystemMetricsService.readSnapshot()
            let bat = BatteryService.readCurrentBattery()
            let storageOverview = await StorageService.loadOverview()
            let agents = await LaunchAgentService.loadAll()
            let fda = PermissionsChecker.checkFullDiskAccess()
            let translocated = TranslocationCheck.isCurrentAppTranslocated

            guard !Task.isCancelled else { return }
            await MainActor.run { [weak self] in
                guard let self = self else { return }
                self.systemMetrics = metrics
                self.battery = bat
                self.storage = storageOverview
                self.launchAgents = agents
                self.fdaStatus = fda
                self.isTranslocated = translocated
                self.isRefreshing = false
                if !self.isScanning && self.cacheEntries.allSatisfy({ $0.sizeBytes == 0 }) {
                    self.loadCatalogPreview()
                }
            }
        }
    }

    func loadCatalogPreview() {
        let bootCamp = storage?.bootCampVolumes ?? []
        cacheEntries = CacheCatalog.discover(
            customExclusions: customExclusions,
            bootCampVolumes: bootCamp
        )
    }

    // MARK: Cleaner Actions

    var selectedCacheEntries: [CacheEntry] {
        cacheEntries.filter { selectedCacheIDs.contains($0.id) && $0.isSelectable }
    }

    var selectedCacheBytes: Int64 {
        selectedCacheEntries.reduce(0) { $0 + $1.sizeBytes }
    }

    var selectedCacheItemCount: Int {
        selectedCacheEntries.reduce(0) { $0 + $1.itemCount }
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
                    // Pre-select nothing in Tier 2; keep Tier 1 unchecked until user chooses explicitly or leave ready.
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
        let targets = selectedCacheEntries
        guard !targets.isEmpty, !isMovingToTrash else { return }
        isMovingToTrash = true
        let exclusions = customExclusions
        let auditLog = auditLogService

        Task.detached(priority: .utility) { [weak self] in
            let report = await CacheCleanerService.moveSelectedToTrash(
                entries: targets,
                customExclusions: exclusions,
                auditLog: auditLog
            )
            let updatedEntries = await CacheCleanerService.scan(
                entries: CacheCatalog.discover(
                    customExclusions: exclusions,
                    bootCampVolumes: []
                )
            )

            await MainActor.run { [weak self] in
                guard let self = self else { return }
                self.lastCleanupReport = report
                self.selectedCacheIDs.removeAll()
                self.cacheEntries = updatedEntries
                self.isMovingToTrash = false
                self.pollInProcessMetrics()
            }
        }
    }

    func addExclusion(path: String) {
        do {
            customExclusions = try exclusionStore.add(path)
            loadCatalogPreview()
        } catch {
            actionFeedback = L10n.fmt("feedback.exclusion_save_failed_format", fallback: "Failed to save exclusion: %@", error.localizedDescription)
        }
    }

    func removeExclusion(path: String) {
        do {
            customExclusions = try exclusionStore.remove(path)
            loadCatalogPreview()
        } catch {
            actionFeedback = L10n.fmt("feedback.exclusion_remove_failed_format", fallback: "Failed to remove exclusion: %@", error.localizedDescription)
        }
    }

    func openAuditLogFolder() {
        let dir = auditLogService.logDirectoryURL
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        NSWorkspace.shared.open(dir)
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
