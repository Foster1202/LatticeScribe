import Foundation

struct AppDirectories: Equatable {
    let applicationSupport: URL
    let models: URL
    let cache: URL
    let huggingFaceCache: URL
    let work: URL
    let logs: URL
    let logFile: URL
    let modelRegistry: URL

    var numbaCache: URL {
        cache.appendingPathComponent("Numba", isDirectory: true)
    }

    static func standard(fileManager: FileManager = .default) -> AppDirectories {
        let home = fileManager.homeDirectoryForCurrentUser
        let applicationSupportRoot = fileManager.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first ?? home.appendingPathComponent("Library/Application Support", isDirectory: true)
        let cacheRoot = fileManager.urls(
            for: .cachesDirectory,
            in: .userDomainMask
        ).first ?? home.appendingPathComponent("Library/Caches", isDirectory: true)
        let libraryRoot = fileManager.urls(
            for: .libraryDirectory,
            in: .userDomainMask
        ).first ?? home.appendingPathComponent("Library", isDirectory: true)

        let applicationSupport = applicationSupportRoot
            .appendingPathComponent("LatticeScribe", isDirectory: true)
        let cache = cacheRoot.appendingPathComponent("LatticeScribe", isDirectory: true)
        let logs = libraryRoot
            .appendingPathComponent("Logs", isDirectory: true)
            .appendingPathComponent("LatticeScribe", isDirectory: true)

        return AppDirectories(
            applicationSupport: applicationSupport,
            models: applicationSupport.appendingPathComponent("Models", isDirectory: true),
            cache: cache,
            huggingFaceCache: applicationSupport
                .appendingPathComponent("Models", isDirectory: true)
                .appendingPathComponent("HuggingFace", isDirectory: true),
            work: cache.appendingPathComponent("Work", isDirectory: true),
            logs: logs,
            logFile: logs.appendingPathComponent("LatticeScribe.log", isDirectory: false),
            modelRegistry: applicationSupport.appendingPathComponent("models.json", isDirectory: false)
        )
    }

    func prepare(fileManager: FileManager = .default) throws {
        let directories = [
            applicationSupport,
            models,
            cache,
            numbaCache,
            huggingFaceCache,
            work,
            logs,
        ]

        for directory in directories {
            try fileManager.createDirectory(
                at: directory,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
        }

        if !fileManager.fileExists(atPath: logFile.path) {
            fileManager.createFile(atPath: logFile.path, contents: nil, attributes: [.posixPermissions: 0o600])
        }
    }
}
