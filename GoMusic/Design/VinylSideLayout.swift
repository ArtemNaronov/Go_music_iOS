import Foundation

enum VinylSide: String, Hashable, Sendable {
    case a = "A"
    case b = "B"

    var title: String {
        switch self {
        case .a: "SIDE A"
        case .b: "SIDE B"
        }
    }
}

struct VinylTrackIndex: Hashable, Sendable {
    let side: VinylSide
    let number: Int
    let globalIndex: Int

    var label: String { "\(side.rawValue)\(number)" }
}

struct VinylSideEntry: Identifiable, Hashable, Sendable {
    let index: VinylTrackIndex
    let track: Track

    var id: String { track.id }
}

struct VinylSideGroup: Identifiable, Hashable, Sendable {
    let side: VinylSide
    let entries: [VinylSideEntry]

    var id: VinylSide { side }
}

/// Splits an album tracklist into vinyl sides.
/// Short albums stay on SIDE A; longer ones get SIDE B.
enum VinylSideLayout {
    static let trackThreshold = 8
    static let durationThreshold: TimeInterval = 22 * 60

    static func groups(for tracks: [Track]) -> [VinylSideGroup] {
        guard !tracks.isEmpty else { return [] }

        let totalDuration = tracks.compactMap(\.duration).reduce(0, +)
        let needsSideB = tracks.count > trackThreshold || totalDuration > durationThreshold

        if !needsSideB {
            let entries = tracks.enumerated().map { offset, track in
                VinylSideEntry(
                    index: VinylTrackIndex(side: .a, number: offset + 1, globalIndex: offset),
                    track: track
                )
            }
            return [VinylSideGroup(side: .a, entries: entries)]
        }

        let split = (tracks.count + 1) / 2
        let sideA = tracks.prefix(split).enumerated().map { offset, track in
            VinylSideEntry(
                index: VinylTrackIndex(side: .a, number: offset + 1, globalIndex: offset),
                track: track
            )
        }
        let sideB = Array(tracks.suffix(from: split)).enumerated().map { offset, track in
            VinylSideEntry(
                index: VinylTrackIndex(side: .b, number: offset + 1, globalIndex: split + offset),
                track: track
            )
        }

        return [
            VinylSideGroup(side: .a, entries: Array(sideA)),
            VinylSideGroup(side: .b, entries: sideB)
        ]
    }
}
