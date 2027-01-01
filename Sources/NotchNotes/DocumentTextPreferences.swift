import AppKit
import Combine

@MainActor
final class DocumentTextPreferences: ObservableObject {
    static let defaultPointSize: CGFloat = 16
    static let range: ClosedRange<CGFloat> = 12...32
    private static let preferenceKey = "document.bodyFontSize"

    @Published private(set) var pointSize: CGFloat
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let saved = defaults.double(forKey: Self.preferenceKey)
        pointSize = saved.isFinite && Self.range.contains(CGFloat(saved))
            ? CGFloat(saved) : Self.defaultPointSize
    }

    var canIncrease: Bool { pointSize < Self.range.upperBound }
    var canDecrease: Bool { pointSize > Self.range.lowerBound }

    func increase() { setPointSize(pointSize + 2) }
    func decrease() { setPointSize(pointSize - 2) }

    func reset() {
        pointSize = Self.defaultPointSize
        defaults.removeObject(forKey: Self.preferenceKey)
    }

    func setPointSize(_ value: CGFloat) {
        guard value.isFinite else { return }
        let size = min(Self.range.upperBound, max(Self.range.lowerBound, value))
        guard size != pointSize else { return }
        pointSize = size
        defaults.set(Double(pointSize), forKey: Self.preferenceKey)
    }
}
