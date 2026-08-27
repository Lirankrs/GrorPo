import Foundation

@MainActor
final class AppEnvironment {
    static let shared = AppEnvironment()

    let preferences: PreferencesStore
    let persistence: PersistenceStore
    let transientStore: TransientStore
    let shelfManager: ShelfManager
    let shakeMonitor: ShakeGestureMonitor
    let hotKeys: GlobalHotKeyCenter
    let folderMonitorCenter: FolderMonitorCenter
    let screenshotMonitor: ScreenshotMonitor
    let notchDropController: NotchDropController
    let smartCollectionMonitorCenter: SmartCollectionMonitorCenter
    let systemMetrics: SystemMetricsMonitor
    let keepAwake: KeepAwakeController
    let secureWork: SecureWorkModeController
    let speedTest: InternetSpeedTestService

    private init() {
        preferences = PreferencesStore()
        persistence = PersistenceStore()
        transientStore = TransientStore()
        shelfManager = ShelfManager(
            persistence: persistence,
            transientStore: transientStore,
            preferences: preferences
        )
        shakeMonitor = ShakeGestureMonitor(preferences: preferences)
        hotKeys = GlobalHotKeyCenter()
        folderMonitorCenter = FolderMonitorCenter(manager: shelfManager)
        screenshotMonitor = ScreenshotMonitor(manager: shelfManager, preferences: preferences)
        notchDropController = NotchDropController(manager: shelfManager, preferences: preferences)
        smartCollectionMonitorCenter = SmartCollectionMonitorCenter(manager: shelfManager)
        systemMetrics = SystemMetricsMonitor()
        keepAwake = KeepAwakeController()
        secureWork = SecureWorkModeController(keepAwake: keepAwake, preferences: preferences)
        speedTest = InternetSpeedTestService()
        shakeMonitor.onShake = { [weak shelfManager] location in
            shelfManager?.createShelf(near: location, reason: .shake)
        }
    }
}
