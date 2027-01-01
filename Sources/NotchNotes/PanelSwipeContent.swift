import AppKit
import SwiftUI

struct PanelSwipeContent<Document: View, Collection: View>: NSViewRepresentable {
    let controller: PanelController
    let document: Document
    let collection: Collection
    @Environment(\.self) private var environment

    func makeNSView(context: Context) -> PanelSwipeContentView {
        let view = PanelSwipeContentView()
        controller.swipeContentView = view
        return view
    }

    func updateNSView(_ view: PanelSwipeContentView, context: Context) {
        let isSwiping = controller.isSwipingNotes
        withTransaction(context.transaction) {
            view.document.rootView = hosted(document, active: !controller.isShowingNotes && !isSwiping)
            view.collection.rootView = hosted(collection, active: controller.isShowingNotes && !isSwiping)
        }
        view.present(showingNotes: controller.isShowingNotes,
                     progress: isSwiping ? controller.backGestureProgress : nil,
                     reduceMotion: controller.reducesMotion)
    }

    private func hosted<Content: View>(_ content: Content, active: Bool) -> AnyView {
        AnyView(content
            .disabled(!environment.isEnabled || !active)
            .accessibilityHidden(!environment.isEnabled || !active)
            .environment(\.self, environment)
            .foregroundStyle(Color(white: 0.92)))
    }
}

/// Keeps both pages laid out so native tracking only moves their existing surfaces.
final class PanelSwipeContentView: NSView {
    let document = NSHostingView(rootView: AnyView(EmptyView()))
    let collection = NSHostingView(rootView: AnyView(EmptyView()))
    private var showingNotes = false
    private var progress: CGFloat?
    private var reduceMotion = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.masksToBounds = true
        for host in [collection, document] {
            host.sizingOptions = []
            host.wantsLayer = true
            addSubview(host)
        }
        document.layer?.backgroundColor = NSColor.black.cgColor
        setAccessibilityElement(false)
    }

    convenience init() { self.init(frame: .zero) }
    required init?(coder: NSCoder) { nil }

    func present(showingNotes: Bool, progress: CGFloat?, reduceMotion: Bool) {
        self.showingNotes = showingNotes
        self.progress = progress.map { min(1, max(0, $0)) }
        self.reduceMotion = reduceMotion
        positionPages()
    }

    override func layout() {
        super.layout()
        positionPages()
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard progress == nil else { return nil }
        return super.hitTest(point)
    }

    private func positionPages() {
        let amount = progress.map { showingNotes ? 1 - $0 : $0 } ?? (showingNotes ? 1 : 0)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        document.isHidden = progress == nil && showingNotes
        collection.isHidden = progress == nil && !showingNotes
        document.alphaValue = reduceMotion ? 1 - amount : 1
        collection.alphaValue = reduceMotion ? amount : 1
        // The document follows the fingers, revealing the collection in its stable position.
        document.frame = bounds.offsetBy(dx: reduceMotion ? 0 : bounds.width * amount, dy: 0)
        collection.frame = bounds
        CATransaction.commit()
    }
}
