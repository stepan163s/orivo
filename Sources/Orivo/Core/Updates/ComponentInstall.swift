import Foundation
import Darwin

enum ComponentInstall {
    static func validate(_ url: URL) throws {
        let info = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard info.isRegularFile == true, info.isSymbolicLink != true, (info.fileSize ?? 0) > 0 else {
            throw CocoaError(.fileReadCorruptFile)
        }
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        guard FileManager.default.isExecutableFile(atPath: url.path) else { throw CocoaError(.fileWriteNoPermission) }
    }

    static func restore(target: URL, backup: URL, name: String) throws {
        let single = name == "TorrServer"
        let dst = single ? target.appendingPathComponent(name) : target
        try validate(single ? backup : backup.appendingPathComponent(name))
        guard renamex_np(backup.path, dst.path, UInt32(RENAME_SWAP)) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
    }

    static func commit(stage: URL, target: URL, backup: URL, name: String) throws {
        let fm = FileManager.default
        let single = name == "TorrServer"
        if single { try fm.createDirectory(at: target, withIntermediateDirectories: true) }
        let src = single ? stage.appendingPathComponent(name) : stage
        let dst = single ? target.appendingPathComponent(name) : target
        try validate(stage.appendingPathComponent(name))
        guard fm.fileExists(atPath: dst.path) else { return try fm.moveItem(at: src, to: dst) }
        if !single {
            for file in try fm.contentsOfDirectory(at: dst, includingPropertiesForKeys: nil) {
                let ext = file.pathExtension.lowercased()
                if ["db","json","config","xml"].contains(ext) || ["Indexers","Data"].contains(file.lastPathComponent) {
                    let copy = src.appendingPathComponent(file.lastPathComponent)
                    if ["serverconfig.json","indexers","data"].contains(file.lastPathComponent.lowercased()),
                       fm.fileExists(atPath: copy.path) { try fm.removeItem(at: copy) }
                    if !fm.fileExists(atPath: copy.path) { try fm.copyItem(at: file, to: copy) }
                }
            }
        }
        if fm.fileExists(atPath: backup.path) { try fm.removeItem(at: backup) }
        try fm.copyItem(at: dst, to: backup)
        // Same-volume atomic exchange. The old version also remains in backup.
        guard renamex_np(src.path, dst.path, UInt32(RENAME_SWAP)) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
    }
}
