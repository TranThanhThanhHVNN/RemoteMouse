import SwiftUI

@main
struct RemoteMouseApp: App {
    @StateObject private var settings = AppSettings()
    @StateObject private var discovery = DiscoveryService()
    @StateObject private var connection = ConnectionManager()

    var body: some Scene {
        WindowGroup {
            MainControlView()
                .environmentObject(settings)
                .environmentObject(discovery)
                .environmentObject(connection)
                .preferredColorScheme(.dark)
                .onAppear {
                    connection.attach(settings: settings, discovery: discovery)
                    discovery.start()
                    if settings.autoConnect {
                        Task {
                            await connection.autoConnect()
                        }
                    }
                }
                .onOpenURL { url in
                    connection.handlePairingURL(url)
                }
        }
    }
}
