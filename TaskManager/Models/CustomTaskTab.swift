import Foundation

struct CustomTaskTab: Identifiable, Codable, Hashable {
    static let maximumNameLength = 30

    var id = UUID()
    var name: String
    var createdAt = Date()

    static func normalizedName(_ value: String) -> String {
        value.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    static func comparisonKey(for value: String) -> String {
        normalizedName(value).folding(
            options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
            locale: .current
        )
    }
}

enum CustomTaskTabError: LocalizedError {
    case emptyName
    case nameTooLong
    case duplicateName
    case tabNotFound
    case taskNotFound

    var errorDescription: String? {
        switch self {
        case .emptyName:
            return "タブ名を入力してください。"
        case .nameTooLong:
            return "タブ名は\(CustomTaskTab.maximumNameLength)文字以内で入力してください。"
        case .duplicateName:
            return "同じ名前のタブがすでにあります。"
        case .tabNotFound:
            return "選択したタブが見つかりません。"
        case .taskNotFound:
            return "選択した予定が見つかりません。"
        }
    }
}
