import OSLog

enum Log {
    private static let subsystem = Bundle.main.bundleIdentifier ?? "com.grorpo.app"

    static let shelf = Logger(subsystem: subsystem, category: "Shelf")
    static let dragDrop = Logger(subsystem: subsystem, category: "DragDrop")
    static let gesture = Logger(subsystem: subsystem, category: "Gesture")
    static let fileActions = Logger(subsystem: subsystem, category: "FileActions")
    static let persistence = Logger(subsystem: subsystem, category: "Persistence")
    static let folderMonitor = Logger(subsystem: subsystem, category: "FolderMonitor")
    static let quickLook = Logger(subsystem: subsystem, category: "QuickLook")
}
