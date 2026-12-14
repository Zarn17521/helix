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
    @Published private(set) var providerPID: Int32 = 0
    @Published private(set) var statusText = "Provider not found"

    private var fileDescriptor: Int32 = -1
    private var mapping: UnsafeMutableRawPointer?
    private var mappedLength = 0

    private init() {}

    func refresh() {
        releaseMapping()

        let directory = LCSharedUtils.appGroupPath().appendingPathComponent("RAMDonor", isDirectory: true)
        let stateURL = directory.appendingPathComponent("provider.json")
        guard let data = try? Data(contentsOf: stateURL),
              let snapshot = try? JSONDecoder().decode(Snapshot.self, from: data),
              snapshot.enabled else {
            isConnected = false
            isMapped = false
            allocatedMB = 0
            providerPID = 0
            statusText = "Provider not found"
            return
        }

        if snapshot.processID <= 0 || (kill(snapshot.processID, 0) != 0 && errno == ESRCH) {
            isConnected = false
            isMapped = false
            allocatedMB = 0
            providerPID = snapshot.processID
            statusText = "Provider process unavailable"
            return
        }

        let poolURL = directory.appendingPathComponent(snapshot.poolFile)
        let descriptor = open(poolURL.path, O_RDWR)
        guard descriptor >= 0 else {
            isConnected = true
            isMapped = false
            allocatedMB = snapshot.allocatedMB
            providerPID = snapshot.processID
            statusText = "Provider ready; pool file unavailable"
            return
        }

        var info = stat()
        guard fstat(descriptor, &info) == 0, info.st_size > 0 else {
            close(descriptor)
            isConnected = true
            isMapped = false
            allocatedMB = snapshot.allocatedMB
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
            providerPID = snapshot.processID
            statusText = "Provider ready; mapping failed"
            return
        }

        fileDescriptor = descriptor
        mapping = region
        mappedLength = length
        isConnected = true
        isMapped = true
        allocatedMB = min(snapshot.allocatedMB, length / (1024 * 1024))
        providerPID = snapshot.processID
        statusText = "Shared pool mapped"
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
