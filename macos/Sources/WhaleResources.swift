import Foundation

enum WhaleResources {
    static func url(forResource name: String, withExtension ext: String, subdirectory: String? = nil) -> URL? {
        #if SWIFT_PACKAGE
        var location = Bundle.module.resourceURL?.appendingPathComponent("Resources", isDirectory: true)
        if let subdirectory { location?.appendPathComponent(subdirectory, isDirectory: true) }
        if let candidate = location?.appendingPathComponent(name).appendingPathExtension(ext),
           FileManager.default.fileExists(atPath: candidate.path) { return candidate }
        #endif
        return Bundle.main.url(forResource: name, withExtension: ext, subdirectory: subdirectory)
    }
}
