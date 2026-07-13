import Foundation

enum RepeatMode: CaseIterable, Identifiable {
    case off
    case all
    case one

    var id: Self { self }

    var systemImage: String {
        switch self {
        case .off: "repeat"
        case .all: "repeat"
        case .one: "repeat.1"
        }
    }

    mutating func toggle() {
        switch self {
        case .off: self = .all
        case .all: self = .one
        case .one: self = .off
        }
    }
}
