import BusMakroKit
import Foundation
import SwiftUI

/// "Was this right?": after you waited at a stop and a bus came, one tap says whether its time was
/// right. Kept on the phone only (no server): the start of the data for correcting OASA's times by
/// line and hour. Debug shows the count.
enum ArrivalFeedback {
    struct Rating: Codable {
        let line: String, stop: String, at: Date, good: Bool
        /// The minutes shown when you opened the stop, and how long it really took.
        let shownMinutes: Int?, waitedMinutes: Int?
    }
    private static var key: String { City.current.key("arrivalFeedback") }

    static var all: [Rating] {
        (UserDefaults.standard.data(forKey: key)).flatMap { try? JSONDecoder().decode([Rating].self, from: $0) } ?? []
    }

    static func record(_ r: Rating) {
        let kept = Array((all + [r]).suffix(500))
        if let d = try? JSONEncoder().encode(kept) { UserDefaults.standard.set(d, forKey: key) }
    }

    /// Of the ratings for a line, the share that said its time was right (nil with fewer than 3).
    static func rightShare(line: String) -> Double? {
        let mine = all.filter { $0.line == line }
        return mine.count < 3 ? nil : Double(mine.filter(\.good).count) / Double(mine.count)
    }
}

/// The question, at the top of the stop's lines once a bus you were waiting for has come.
struct FeedbackCard: View {
    let line: String
    let answer: (Bool?) -> Void

    var body: some View {
        HStack(spacing: 10) {
            Text("Did the \(line) come when BusMakro said?").font(.scaled(13, .semibold))
            Spacer(minLength: 4)
            Button { answer(true) } label: { Image(systemName: "hand.thumbsup.fill").frame(width: 36, height: 36) }
                .accessibilityLabel(Text("Yes, on time"))
            Button { answer(false) } label: { Image(systemName: "hand.thumbsdown.fill").frame(width: 36, height: 36) }
                .accessibilityLabel(Text("No, it wasn't"))
            Button { answer(nil) } label: { Image(systemName: "xmark").font(.caption.bold()).frame(width: 30, height: 36) }
                .foregroundStyle(.secondary).accessibilityLabel(Text("Not now"))
        }
        .buttonStyle(.plain).foregroundStyle(Color.strongBlue)
        .padding(.horizontal, 12).padding(.vertical, 6)
        .card()
        .transition(.move(edge: .top).combined(with: .opacity))
    }
}
