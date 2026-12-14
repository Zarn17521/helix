import SwiftUI

struct HelixRAMDonorSettingsView: View {
    @ObservedObject private var donor = HelixRAMDonorClient.shared

    var body: some View {
        Form {
            Section {
                HStack(spacing: 12) {
                    Image(systemName: "memorychip.fill")
                        .font(.system(size: 28, weight: .semibold))
                        .foregroundStyle(.blue)
                        .frame(width: 46, height: 46)
                        .background(.blue.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                    VStack(alignment: .leading, spacing: 4) {
                        Text("RAM Donor").font(.headline)
                        Text(donor.statusText).font(.subheadline).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Circle()
                        .fill(donor.isMapped ? Color.green : Color.gray)
                        .frame(width: 9, height: 9)
                }
                .padding(.vertical, 4)
            }

            Section("Provider") {
                LabeledContent("Connection", value: donor.isConnected ? "Connected" : "Unavailable")
                LabeledContent("Shared pool", value: donor.isMapped ? "\(donor.allocatedMB) MB mapped" : "Not mapped")
                LabeledContent("Provider PID", value: donor.providerPID > 0 ? String(donor.providerPID) : "—")
                Button {
                    donor.refresh()
                } label: {
                    Label("Refresh connection", systemImage: "arrow.clockwise")
                }
            }

            Section("How it works") {
                Text("SideStore provides a file-backed shared memory region through the shared App Group. Helix maps that region into its runtime when the provider is available.")
                    .font(.footnote)
                Text("A mapped pool is not automatically extra physical RAM. iOS still controls memory pressure, and guest apps benefit only when a compatible guest allocator explicitly uses this region.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("RAM Donor")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { donor.refresh() }
    }
}
