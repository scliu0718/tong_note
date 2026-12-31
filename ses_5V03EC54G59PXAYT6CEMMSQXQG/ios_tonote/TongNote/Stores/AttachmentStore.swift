import Foundation
import ImageIO
import UIKit

@MainActor
final class AttachmentStore {
    static let shared = AttachmentStore()

    private let storage = TongStorage.shared
    private let imageExtensions: Set<String> = [
        "png", "jpg", "jpeg", "gif", "webp", "heic", "heif", "tiff", "tif", "bmp"
    ]

    private init() {}

    func importImage(data: Data, noteId: String) -> String? {
        guard let ext = inferImageExtension(data) else { return nil }
        let safeNoteId = noteId.uppercased()
        let directory = storage.attachmentsURL.appendingPathComponent(safeNoteId, isDirectory: true)
        let filename = "\(newUUID()).\(ext)"
        let target = directory.appendingPathComponent(filename)
        do {
            try FileManager.default.createDirectory(
                at: directory,
                withIntermediateDirectories: true
            )
            try data.write(to: target, options: .atomic)
            return "attachments/\(safeNoteId)/\(filename)"
        } catch {
            storage.record(error)
            return nil
        }
    }

    func absoluteURL(for relativePath: String) -> URL {
        storage.rootURL.appendingPathComponent(relativePath)
    }

    func exists(_ relativePath: String) -> Bool {
        FileManager.default.fileExists(atPath: absoluteURL(for: relativePath).path)
    }

    func image(for relativePath: String, maxDimension: CGFloat = 2048) -> UIImage? {
        let url = absoluteURL(for: relativePath)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxDimension,
            kCGImageSourceShouldCacheImmediately: true
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(
            source,
            0,
            options as CFDictionary
        ) else {
            return UIImage(contentsOfFile: url.path)
        }
        return UIImage(cgImage: cgImage)
    }

    func removeAttachments(noteId: String) {
        let names = Set([noteId, noteId.uppercased(), noteId.lowercased()])
        for name in names {
            let directory = storage.attachmentsURL.appendingPathComponent(name)
            guard FileManager.default.fileExists(atPath: directory.path) else { continue }
            do {
                try FileManager.default.removeItem(at: directory)
            } catch {
                storage.record(error)
            }
        }
    }

    func removeAttachmentsIfUnreferenced(noteId: String) {
        let marker = "attachments/\(noteId.uppercased())/"
        let referenced = NoteStore.shared.notes.contains { note in
            !note.purged && note.body.uppercased().contains(marker)
        }
        if !referenced {
            removeAttachments(noteId: noteId)
        }
    }

    private func inferImageExtension(_ data: Data) -> String? {
        let bytes = [UInt8](data.prefix(16))
        if bytes.count >= 8, Array(bytes[0..<8]) == [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A] {
            return "png"
        }
        if bytes.count >= 3, Array(bytes[0..<3]) == [0xFF, 0xD8, 0xFF] {
            return "jpg"
        }
        if bytes.count >= 6, String(bytes: bytes[0..<6], encoding: .ascii)?.hasPrefix("GIF8") == true {
            return "gif"
        }
        if bytes.count >= 12,
           String(bytes: bytes[0..<4], encoding: .ascii) == "RIFF",
           String(bytes: bytes[8..<12], encoding: .ascii) == "WEBP" {
            return "webp"
        }
        if bytes.count >= 12 {
            let brand = String(bytes: bytes[8..<12], encoding: .ascii)?.lowercased() ?? ""
            if ["heic", "heix", "hevc", "hevx", "mif1", "msf1"].contains(brand) {
                return "heic"
            }
        }
        if bytes.count >= 4 {
            if Array(bytes[0..<4]) == [0x49, 0x49, 0x2A, 0x00] ||
                Array(bytes[0..<4]) == [0x4D, 0x4D, 0x00, 0x2A] {
                return "tiff"
            }
            if Array(bytes[0..<2]) == [0x42, 0x4D] {
                return "bmp"
            }
        }
        return nil
    }
}
