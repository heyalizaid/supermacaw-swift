import AppTrackingTransparency
import SuperMacaw
import SwiftUI

@main
struct PartnerDemo: App {
    var body: some Scene {
        WindowGroup { DemoScreen() }
    }
}

struct DemoScreen: View {
    @State private var client: SuperMacaw?
    @State private var pendingLink: URL?
    @State private var code = ""
    @State private var status = "Ready to test"
    @State private var busy = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("SuperMacaw · Test mode").font(.headline).foregroundColor(.blue)
                Text("Follow a referral").font(.largeTitle.bold())
                Text("Allow this demo to send an installation ID and referral evidence to measure partner activity. No live revenue or commissions.")
                    .foregroundColor(.secondary)
                VStack(alignment: .leading, spacing: 16) {
                    Text(busy ? "Checking…" : status).font(.headline)
                    if let sdk = client {
                        TextField("Test reference or click ID", text: $code)
                            .disableAutocorrection(true).textInputAutocapitalization(.never)
                            .textFieldStyle(.roundedBorder)
                        Button("Check referral") {
                            run { show(try await sdk.redeem(code)) }
                        }.disabled(code.isEmpty)
                        Button("Simulate signup") {
                            run {
                                try await sdk.identify("demo_42")
                                try await sdk.signup("demo_42")
                                status = "Test account observed. Backend verification is separate."
                            }
                        }
                        Button("Finish tutorial") {
                            run {
                                try await sdk.track("tutorial.done")
                                status = "Test event recorded"
                            }
                        }
                    } else {
                        Button("Allow and test first open") { run { try await begin() } }
                    }
                }
                .disabled(busy)
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .tint(.primary)
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.background, in: RoundedRectangle(cornerRadius: 24))
            }
            .padding(24)
        }
        .background(Color.blue.opacity(0.05))
        .onOpenURL { url in
            guard let sdk = client else {
                pendingLink = url
                return
            }
            run {
                if let receipt = try await sdk.handleURL(url) { show(receipt) }
            }
        }
    }

    @MainActor
    private func run(_ action: @escaping @MainActor () async throws -> Void) {
        busy = true
        Task {
            defer { busy = false }
            do { try await action() }
            catch let error as AttributionError { status = error.localizedDescription }
            catch { status = "Check the demo setup and try again." }
        }
    }

    @MainActor
    private func begin() async throws {
        let environment = ProcessInfo.processInfo.environment
        guard let key = environment["SUPERMACAW_KEY"] else {
            status = "Set SUPERMACAW_KEY in the Xcode scheme."
            return
        }
        guard await ATTrackingManager.requestTrackingAuthorization() == .authorized else {
            status = "Tracking is off. You can keep using the app."
            pendingLink = nil
            return
        }
        let sdk = try SuperMacaw(publishableKey: key, linkHost: environment["SUPERMACAW_HOST"], test: true)
        let initial = pendingLink
        pendingLink = nil
        show(try await sdk.start(url: initial))
        client = sdk
        if let later = pendingLink, let receipt = try await sdk.handleURL(later) { show(receipt) }
        pendingLink = nil
    }

    private func show(_ receipt: Receipt) {
        status = receipt.attributed ? "Referral matched" : "Open recorded without a match"
    }
}
