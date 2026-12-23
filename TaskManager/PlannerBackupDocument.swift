import Foundation
import SwiftUI
import UniformTypeIdentifiers

struct PlannerBackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }

    let backup: PlannerBackup

    init(backup: PlannerBackup) {
        self.backup = backup
    }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else {
            throw PlannerBackupError.invalidFormat
        }
        backup = try Self.decode(data)
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        try backup.validate()
        return FileWrapper(regularFileWithContents: try Self.encode(backup))
    }

    static func decode(_ data: Data) throws -> PlannerBackup {
        let backup: PlannerBackup
        do {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            backup = try decoder.decode(PlannerBackup.self, from: data)
        } catch {
            throw PlannerBackupError.invalidFormat
        }

        try backup.validate()
        return backup
    }

    private static func encode(_ backup: PlannerBackup) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(backup)
    }
}
