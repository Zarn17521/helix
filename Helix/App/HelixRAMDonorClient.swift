import Foundation
import Combine
import Darwin

@MainActor
final class HelixRAMDonorClient: ObservableObject {
    static let shared = HelixRAMDonorClient()

    struct Snapshot: Decodable {
        let version: Int
        let enabled: Bool
        let allocatedMB: Int
        let processID: Int32
        let updatedAt: Date
        let poolFile: String
    }

    @Published private(set) var isConnected = false
    @Published private(set) var isMapped = false
    @Published private(set) var allocatedMB = 0
    @Published private(set) var poolBytes: Int64 = 0
    @Published private(set) var providerPID: Int32 = 0
    @Published private(set) var statusText = "Provider not found"
    @Published private(set) var lastRefresh: Date?
    @Published private(set) var readTestStatus = "Not tested"
    @Published private(set) var writeTestStatus = "Not tested"
    @Published private(set) var allocationTestStatus = "Not tested"
    @Published private(set) var diagnosticNote = "Run diagnostics to check file access and local allocation."

    private var fileDescriptor: Int32 = -1
    private var mapping: UnsafeMutableRawPointer?
    private var mappedLength = 0
    private var donorDirectory: URL?

    private init() {}

    func refresh() {
        releaseMapping()
        lastRefresh = Date()
        readTestStatus = "Not tested"
        writeTestStatus = "Not tested"
        allocationTestStatus = "Not tested"
        diagnosticNote = "Connection refreshed. Run diagnostics to test access."

        let directory = LCSharedUtils.appGroupPath().appendingPathComponent("RAMDonor", isDirectory: true)
        donorDirectory = directory
        let stateURL = directory.appendingPathComponent("provider.json")
        guard let data = try? Data(contentsOf: stateURL),
              let snapshot = try? JSONDecoder().decode(Snapshot.self, from: data),
              snapshot.enabled else {
            isConnected = false
            isMapped = false
            allocatedMB = 0
            poolBytes = 0
            providerPID = 0
            statusText = "Provider not found or disabled"
            return
        }

        let poolURL = directory.appendingPathComponent(snapshot.poolFile)
        guard FileManager.default.fileExists(atPath: poolURL.path) else {
            isConnected = false
            isMapped = false
            allocatedMB = 0
            poolBytes = 0
            providerPID = snapshot.processID
            statusText = "Shared pool file unavailable"
            return
        }
        let descriptor = open(poolURL.path, O_RDWR)
        guard descriptor >= 0 else {
            isConnected = true
            isMapped = false
            allocatedMB = snapshot.allocatedMB
            poolBytes = 0
            providerPID = snapshot.processID
            statusText = "Provider ready; pool file cannot be opened"
            return
        }

        var info = stat()
        guard fstat(descriptor, &info) == 0, info.st_size > 0 else {
            close(descriptor)
            isConnected = true
            isMapped = false
            allocatedMB = snapshot.allocatedMB
            poolBytes = 0
            providerPID = snapshot.processID
            statusText = "Provider ready; pool is empty"
            return
        }

        let length = Int(info.st_size)
        let region = mmap(nil, length, PROT_READ | PROT_WRITE, MAP_SHARED, descriptor, 0)
        guard region != MAP_FAILED else {
            close(descriptor)
            isConnected = true
            isMapped = false
            allocatedMB = snapshot.allocatedMB
            poolBytes = info.st_size
            providerPID = snapshot.processID
            statusText = "Provider ready; mapping failed"
            return
        }

        fileDescriptor = descriptor
        mapping = region
        mappedLength = length
        isConnected = true
        isMapped = true
        poolBytes = info.st_size
        allocatedMB = min(snapshot.allocatedMB, length / (1024 * 1024))
        providerPID = snapshot.processID
        statusText = "Shared pool mapped"
    }

    func runDiagnostics() {
        guard isConnected, isMapped, fileDescriptor >= 0, let directory = donorDirectory else {
            readTestStatus = "Skipped"
            writeTestStatus = "Skipped"
            allocationTestStatus = "Skipped"
            diagnosticNote = "A provider pool must be mapped before diagnostics can run."
            return
        }

        // Read-only probe of the provider pool. Never write test bytes into the live donor pool.
        var byte: UInt8 = 0
        let bytesRead = pread(fileDescriptor, &byte, 1, 0)
        readTestStatus = bytesRead == 1 ? "PASS · pool readable" : "FAIL · \(String(cString: strerror(errno)))"

        // Write test uses a disposable probe file in the shared directory, not pool.bin.
        let probeURL = directory.appendingPathComponent(".helix-ramdonor-probe-\(UUID().uuidString)")
        do {
            try Data([0x48, 0x45, 0x4C, 0x49, 0x58]).write(to: probeURL, options: .atomic)
            let verify = try Data(contentsOf: probeURL)
            try FileManager.default.removeItem(at: probeURL)
            writeTestStatus = verify == Data([0x48, 0x45, 0x4C, 0x49, 0x58]) ? "PASS · shared folder writable" : "FAIL · verification mismatch"
        } catch {
            try? FileManager.default.removeItem(at: probeURL)
            writeTestStatus = "FAIL · \(error.localizedDescription)"
        }

        // This checks ordinary local allocation only; it does not claim donor allocator use.
        let testSize = 1024 * 1024
        let buffer = UnsafeMutableRawPointer.allocate(byteCount: testSize, alignment: 16)
        buffer.initializeMemory(as: UInt8.self, repeating: 0xA5, count: testSize)
        let allocationOK = buffer.load(as: UInt8.self) == 0xA5
        buffer.deallocate()
        allocationTestStatus = allocationOK ? "PASS · local 1 MB allocate/release" : "FAIL · local allocation check"
        diagnosticNote = "These checks verify file access and local memory only. Guest allocator consumption of the donor pool is not yet verified."
    }

    private func releaseMapping() {
        if let region = mapping, mappedLength > 0 {
            munmap(region, mappedLength)
        }
        mapping = nil
        mappedLength = 0
        if fileDescriptor >= 0 {
            close(fileDescriptor)
        }
        fileDescriptor = -1
    }
}
