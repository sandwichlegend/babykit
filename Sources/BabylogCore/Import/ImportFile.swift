import Foundation

public enum ImportFileError: Error, Equatable {
    case unrecognizedFile
}

/// A file a Member picked to import, read as the export it is.
public enum ImportSource: Sendable {
    case babylog(FamilyArchive)
    case mango(MangoArchive)

    public static func detect(_ data: Data) throws -> ImportSource {
        guard data.starts(with: [0x50, 0x4B, 0x03, 0x04]) else {
            guard FamilyArchive.headerVersion(of: data) != nil else { throw ImportFileError.unrecognizedFile }
            return .babylog(try FamilyArchive.decode(data))
        }
        let zip = try ZipArchive(data)
        // A babylog Export holds spreadsheet files named like Mango's, so its JSON file decides first.
        if let json = FamilyArchive.jsonEntry(in: zip) {
            return .babylog(try FamilyArchive.decode(json))
        }
        do {
            return .mango(try MangoArchive(zip: zip))
        } catch MangoImportError.notAMangoExport {
            throw ImportFileError.unrecognizedFile
        }
    }
}
