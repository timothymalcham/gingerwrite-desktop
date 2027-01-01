import Foundation

struct Novel: Identifiable, Equatable, Sendable {
    let id: String
    var title: String
    var language: String
    var timeZone: String
}

struct Act: Identifiable, Equatable, Sendable {
    let id: String
    let novelID: String
    var title: String
    var position: Int
}

struct ChapterSummary: Identifiable, Equatable, Sendable {
    let id: String
    var actID: String
    var title: String
    var position: Int
    var revision: Int
    var wordCount: Int
}

struct Chapter: Identifiable, Equatable, Sendable {
    var summary: ChapterSummary
    var body: String
    var id: String { summary.id }
    var revision: Int { summary.revision }
    var wordCount: Int { summary.wordCount }
}

struct WritingGoal: Equatable, Sendable {
    let target: Int
    let deadline: String
}

struct Library: Sendable {
    var novels: [Novel] = []
    var acts: [Act] = []
    var chapters: [ChapterSummary] = []
    var goals: [String: WritingGoal] = [:]
    var progress: [String: Int] = [:]
    var chapterProgress: [String: Int] = [:]

    func openingActTitle(for chapter: ChapterSummary) -> String? {
        let first = chapters.filter { $0.actID == chapter.actID }.min { $0.position < $1.position }
        guard first?.id == chapter.id else { return nil }
        return acts.first { $0.id == chapter.actID }?.title
    }
}

enum WordCounter {
    static let version = 1
    // A word is a run of letters/numbers/marks, with internal apostrophes or hyphens.
    // Unspaced scripts count as one run; this is deliberately not linguistic segmentation.
    private static let expression = try! NSRegularExpression(
        pattern: #"[\p{L}\p{N}][\p{L}\p{N}\p{M}]*(?:['’\-][\p{L}\p{N}][\p{L}\p{N}\p{M}]*)*"#)

    static func count(_ text: String) -> Int {
        expression.numberOfMatches(in: text, range: NSRange(text.startIndex..., in: text))
    }
}

enum ManuscriptExport {
    static func text(novel: Novel, acts: [Act], chapters: [Chapter]) -> String {
        var sections = [novel.title]
        for act in acts.filter({ $0.novelID == novel.id }).sorted(by: { $0.position < $1.position }) {
            sections.append(act.title)
            for chapter in chapters.filter({ $0.summary.actID == act.id }).sorted(by: {
                $0.summary.position < $1.summary.position
            }) {
                sections.append(chapter.summary.title + "\n\n" + chapter.body)
            }
        }
        return sections.joined(separator: "\n\n")
    }
}

// Swift String equality treats canonically equivalent Unicode as equal. Manuscripts
// require byte identity so changing normalization still advances the revision.
enum TextIdentity {
    static func equal(_ lhs: String, _ rhs: String) -> Bool { lhs.utf8.elementsEqual(rhs.utf8) }
}
