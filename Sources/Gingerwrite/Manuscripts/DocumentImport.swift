import AppKit
import UniformTypeIdentifiers

struct ImportedDocument: Equatable, Sendable {
    enum Format: String, Equatable, Sendable {
        case markdown = "Markdown"
        case word = "Word document"
    }

    let sourceName: String
    let chapterTitle: String
    let body: String
    let format: Format
}

enum ManuscriptImporter {
    static let markdownExtensions = ["md", "markdown", "mdown", "mkd", "mkdn"]
    static let markdownDocumentTypes: [UTType] = markdownExtensions.compactMap {
        UTType(filenameExtension: $0)
    }
    static let wordDocumentType = UTType(filenameExtension: "docx")!
    static let allowedContentTypes: [UTType] = markdownDocumentTypes + [wordDocumentType]

    static func load(from url: URL) throws -> ImportedDocument {
        let accessed = url.startAccessingSecurityScopedResource()
        defer {
            if accessed { url.stopAccessingSecurityScopedResource() }
        }

        let sourceName = url.lastPathComponent
        let chapterTitle = url.deletingPathExtension().lastPathComponent
        let contentType = try? url.resourceValues(forKeys: [.contentTypeKey]).contentType

        if markdownDocumentTypes.contains(where: { contentType?.conforms(to: $0) == true })
            || markdownExtensions.contains(url.pathExtension.lowercased())
        {
            return try ImportedDocument(
                sourceName: sourceName,
                chapterTitle: chapterTitle,
                body: String(contentsOf: url, encoding: .utf8),
                format: .markdown)
        }

        if contentType?.conforms(to: wordDocumentType) == true
            || url.pathExtension.caseInsensitiveCompare("docx") == .orderedSame
        {
            let document = try NSAttributedString(
                url: url,
                options: [.documentType: NSAttributedString.DocumentType.officeOpenXML],
                documentAttributes: nil)
            return ImportedDocument(
                sourceName: sourceName,
                chapterTitle: chapterTitle,
                body: document.string,
                format: .word)
        }

        throw CocoaError(.fileReadUnsupportedScheme)
    }
}
