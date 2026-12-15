import SwiftUI

struct HelixRAMDonorSettingsView: View {
    @ObservedObject private var donor = HelixRAMDonorClient.shared
    @AppStorage("helix.ramDonor.autoRefresh") private var autoRefresh = true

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

            Section("Connection") {
                LabeledContent("Provider", value: donor.isConnected ? "Connected" : "Unavailable")
                LabeledContent("Shared pool", value: donor.isMapped ? "\(donor.allocatedMB) MB mapped" : "Not mapped")
                LabeledContent("Pool file size", value: ByteCountFormatter.string(fromByteCount: donor.poolBytes, countStyle: .memory))
                LabeledContent("Provider PID", value: donor.providerPID > 0 ? String(donor.providerPID) : "—")
                LabeledContent("Last checked", value: donor.lastRefresh?.formatted(date: .omitted, time: .standard) ?? "Never")
                Button {
                    donor.refresh()
                } label: {
                    Label("Refresh connection", systemImage: "arrow.clockwise")
                }
            }

            Section("Diagnostics") {
                diagnosticRow("Pool read test", result: donor.readTestStatus)
                diagnosticRow("Shared folder write test", result: donor.writeTestStatus)
                diagnosticRow("Local allocation / release", result: donor.allocationTestStatus)

                Button {
                    donor.runDiagnostics()
                } label: {
                    Label("Run diagnostics", systemImage: "stethoscope")
                }
                .disabled(!donor.isMapped)

                Text(donor.diagnosticNote)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section("Settings") {
                Toggle("Refresh when this page opens", isOn: $autoRefresh)
            }

            Section("Runtime integration") {
                LabeledContent("Guest allocator", value: "Not verified")
                Text("The checks above verify provider-file access and Helix's local memory allocation only. They do not prove that a game allocator is consuming the donor pool. Guest allocator integration and in-game runtime reporting still need a separate implementation and device test.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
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
        .onAppear {
            if autoRefresh { donor.refresh() }
        }
    }

    @ViewBuilder
    private func diagnosticRow(_ title: String, result: String) -> some View {
        LabeledContent {
            Text(result)
                .font(.footnote)
                .foregroundStyle(result.hasPrefix("PASS") ? .green : result.hasPrefix("FAIL") ? .red : .secondary)
                .multilineTextAlignment(.trailing)
        } label: {
            Text(title)
        }
    }
}
