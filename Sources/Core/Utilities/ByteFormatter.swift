import Foundation

public enum ByteFormatter {
    /// Formats disk, SSD, cache, snapshot, and Boot Camp sizes using base-10 (`.file`).
    public static func formatDisk(_ bytes: Int64) -> String {
        let clamped = max(0, bytes)
        return ByteCountFormatter.string(fromByteCount: clamped, countStyle: .file)
    }

    /// Formats unsigned disk sizes using base-10 (`.file`), clamping values above `Int64.max`.
    public static func formatDisk(_ bytes: UInt64) -> String {
        let clamped = bytes > UInt64(Int64.max) ? Int64.max : Int64(bytes)
        return formatDisk(clamped)
    }

    /// Formats RAM and swap sizes using base-2 (`.memory`).
    public static func formatMemory(_ bytes: Int64) -> String {
        let clamped = max(0, bytes)
        return ByteCountFormatter.string(fromByteCount: clamped, countStyle: .memory)
    }

    /// Formats unsigned RAM and swap sizes using base-2 (`.memory`).
    public static func formatMemory(_ bytes: UInt64) -> String {
        let clamped = bytes > UInt64(Int64.max) ? Int64.max : Int64(bytes)
        return formatMemory(clamped)
    }

    /// Formats RAM and swap sizes in exact base-2 GiB with two decimal places.
    public static func formatMemoryGiB(_ bytes: UInt64) -> String {
        let gib = Double(bytes) / 1_073_741_824.0
        return String(format: "%.2f GiB", gib)
    }
}
