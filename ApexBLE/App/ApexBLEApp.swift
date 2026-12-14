import SwiftData
import SwiftUI

@main
struct ApexBLEApp: App {
    @State private var appState = AppState()

    var body: some Scene {
        WindowGroup {
            TabView(selection: $appState.selectedTab) {
                ScannerCockpitView(
                    scannerVM: appState.scannerVM,
                    telemetryVM: appState.telemetryVM,
                    liveActivityManager: appState.liveActivityManager,
                    onOpenGraph: { appState.selectedTab = .telemetry }
                )
                .tabItem {
                    Label("Cockpit", systemImage: "antenna.radiowaves.left.and.right")
                }
                .tag(AppState.CockpitTab.cockpit)

                HexStreamView(viewModel: appState.hexStreamVM)
                    .tabItem {
                        Label("Hex Stream", systemImage: "memorychip")
                    }
                    .tag(AppState.CockpitTab.hexStream)

                GATTTreeView(
                    scannerVM: appState.scannerVM,
                    telemetryVM: appState.telemetryVM,
                    onOpenGraph: { appState.selectedTab = .telemetry }
                )
                .tabItem {
                    Label("GATT Tree", systemImage: "point.3.connected.trianglepath.dotted")
                }
                .tag(AppState.CockpitTab.gattTree)

                TelemetryDashboardView(
                    scannerVM: appState.scannerVM,
                    telemetryVM: appState.telemetryVM,
                    liveActivityManager: appState.liveActivityManager
                )
                .tabItem {
                    Label("Telemetry", systemImage: "waveform.path.ecg")
                }
                .tag(AppState.CockpitTab.telemetry)
            }
            .tint(AvionicsColors.aviationAmber)
            .preferredColorScheme(.dark)
            .onAppear {
                appState.scannerVM.start()
            }
        }
        .modelContainer(appState.modelContainer)
    }
}
