import AppKit
import Combine

@MainActor
final class DocumentTextPreferences: ObservableObject {
    static let defaultPointSize: CGFloat = 16
    static let range: ClosedRange<CGFloat> = 12...32
    private static let preferenceKey = "document.bodyFontSize"

    @Published private(set) var pointSize: CGFloat
    private let defaults: UserDefaults
    private var magnificationStartSize: CGFloat?
    private var magnificationBaseSize: CGFloat = 16
    private var magnificationAmount: CGFloat = 0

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

    func beginMagnification() {
        magnificationStartSize = pointSize
        magnificationBaseSize = pointSize
        magnificationAmount = 0
    }

    func magnify(by delta: CGFloat) {
        guard delta.isFinite else { return }
        if magnificationStartSize == nil { beginMagnification() }
        magnificationAmount += delta
        let desiredSize = magnificationBaseSize * (1 + magnificationAmount)
        setPointSize(desiredSize)
        if desiredSize <= Self.range.lowerBound || desiredSize >= Self.range.upperBound {
            magnificationBaseSize = pointSize
            magnificationAmount = 0
        }
    }

    func endMagnification(cancelled: Bool = false) {
        if cancelled, let magnificationStartSize { setPointSize(magnificationStartSize) }
        magnificationStartSize = nil
        magnificationAmount = 0
    }

    func reset() {
        pointSize = Self.defaultPointSize
        defaults.removeObject(forKey: Self.preferenceKey)
    }

    private func setPointSize(_ value: CGFloat) {
        guard !value.isNaN else { return }
        let size = min(Self.range.upperBound, max(Self.range.lowerBound, value))
        guard size != pointSize else { return }
        pointSize = size
        defaults.set(Double(pointSize), forKey: Self.preferenceKey)
    }
}
