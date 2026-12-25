import SwiftUI

@main
struct FieldLogApp: App {
    @State private var store = VisitStore.live()

    var body: some Scene {
        WindowGroup {
            TodayVisitsView(store: store)
        }
    }
}

extension VisitStore {
    /// The app's real dependencies: a JSON file in Application Support and the local stub server.
    ///
    /// `FIELDLOG_SYNC_URL` can override the stub URL (the run script sets it to match the stub's port).
    static func live() -> VisitStore {
        let environmentURL = ProcessInfo.processInfo.environment["FIELDLOG_SYNC_URL"]
            .flatMap(URL.init(string:))
        let baseURL = environmentURL ?? URL(string: "http://127.0.0.1:8080")!

        return VisitStore(
            persistence: FileVisitPersistence(),
            api: RemoteSyncAPI(baseURL: baseURL),
            photoStore: PhotoStore()
        )
    }
}
