import AppKit
import QuartzCore

/// Tints matching rows and marks the exact cells above them without intercepting terminal input.
@MainActor
final class FindHighlightView: NSView {
    struct Highlights: Equatable {
        var rows: [CGRect] = []
        var currentRows: [CGRect] = []
        var matches: [CGRect] = []
        var currentMatches: [CGRect] = []
    }

    private let rows = CAShapeLayer()
    private let currentRows = CAShapeLayer()
    private let matches = CAShapeLayer()
    private let currentMatches = CAShapeLayer()
    private(set) var shown = Highlights()

    override var isOpaque: Bool { false }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layerContentsRedrawPolicy = .never
        layer?.masksToBounds = true
        autoresizingMask = [.width, .height]
        isHidden = true
        setAccessibilityElement(false)
        for highlight in [rows, currentRows, matches, currentMatches] { layer?.addSublayer(highlight) }
        currentMatches.lineWidth = 1
    }

    required init?(coder: NSCoder) { fatalError("Programmatic views only") }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for highlight in [rows, currentRows, matches, currentMatches] { highlight.frame = bounds }
        CATransaction.commit()
    }

    func applyColors(match: NSColor, current: NSColor) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        rows.fillColor = match.withAlphaComponent(0.10).cgColor
        currentRows.fillColor = current.withAlphaComponent(0.14).cgColor
        matches.fillColor = match.withAlphaComponent(0.30).cgColor
        currentMatches.fillColor = current.withAlphaComponent(0.18).cgColor
        currentMatches.strokeColor = current.withAlphaComponent(0.95).cgColor
        CATransaction.commit()
    }

    func show(_ highlights: Highlights) {
        guard highlights != shown else { return }
        shown = highlights
        isHidden = highlights.rows.isEmpty && highlights.currentRows.isEmpty
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        rows.path = path(for: highlights.rows)
        currentRows.path = path(for: highlights.currentRows)
        matches.path = path(for: highlights.matches, inset: 0.5)
        currentMatches.path = path(for: highlights.currentMatches, inset: 0.5)
        CATransaction.commit()
    }

    func clear() { show(Highlights()) }

    private func path(for rects: [CGRect], inset: CGFloat = 0) -> CGPath? {
        guard !rects.isEmpty else { return nil }
        let path = CGMutablePath()
        if inset == 0 {
            path.addRects(rects)
        } else {
            for rect in rects {
                path.addRoundedRect(in: rect.insetBy(dx: inset, dy: inset), cornerWidth: 3, cornerHeight: 3)
            }
        }
        return path
    }
}
