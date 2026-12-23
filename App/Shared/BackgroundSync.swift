/// Lets writes from a widget, Live Activity, or notification action send to iCloud before iOS suspends the app.
/// The widget extension compiles this file too but has no iCloud sync, so the app connects the handler.
@MainActor
enum BackgroundSync {
    static var prepareHandler: (@MainActor () async throws -> Void)?
    static var flushHandler: (@MainActor () async -> Void)?

    static func flush() async {
        await flushHandler?()
    }
}
