import AppKit

/// Home as a picture, for its blur. Glass exists only on screen, so a plain shade stands in for it.
extension HomeView {
    func drawingChanged() { (blur.isStale, veilBlur.isStale) = (true, true) }

    /// Everything under the app list and folders, in half of its points. `withOverlays`: those too.
    func drawing(withOverlays: Bool = false) -> CGImage? {
        let scale: CGFloat = 0.5
        let size = CGSize(width: (bounds.width * scale).rounded(), height: (bounds.height * scale).rounded())
        guard size.width >= 8, size.height >= 8, let space = CGColorSpace(name: CGColorSpace.sRGB), let context = CGContext(
            data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0, space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.scaleBy(x: scale, y: scale)
        context.interpolationQuality = .low
        if let image = picture ?? backdrop?.image {
            let fill = max(bounds.width / CGFloat(image.width), bounds.height / CGFloat(image.height))
            let (width, height) = (CGFloat(image.width) * fill, CGFloat(image.height) * fill)
            context.draw(image, in: CGRect(x: (bounds.width - width) / 2, y: (bounds.height - height) / 2, width: width, height: height))
        }
        // Glass exists only on screen, so a plain shade stands in for it.
        for (rect, corner) in [(dock.frame, dock.corner), (capsule.frame, capsule.frame.height / 2)] {
            context.addPath(CGPath(roundedRect: rect, cornerWidth: min(corner, rect.height / 2), cornerHeight: min(corner, rect.height / 2), transform: nil))
            context.setFillColor(gray: 1, alpha: 0.18)
            context.fillPath()
        }
        let share = withOverlays ? min(max(listShare.value, 0), 1) : 0
        for cell in cells.values where share < 1 {
            let frame = frame(of: cell)
            guard frame.intersects(bounds) else { continue }
            context.saveGState()
            context.translateBy(x: frame.minX, y: frame.minY)
            cell.layer.render(in: context)
            context.restoreGState()
        }
        if withOverlays { drawOverlays(in: context, share) }
        return context.makeImage()
    }
    private func drawOverlays(in context: CGContext, _ share: CGFloat) {
        func cover(_ shade: CGFloat, _ alpha: CGFloat) {
            context.saveGState()
            context.setAlpha(alpha)
            if let image = backdrop?.image { context.draw(image, in: bounds) }
            context.restoreGState()
            context.setFillColor(gray: 0, alpha: shade * alpha)
            context.fill(bounds)
        }
        func glass(_ rect: CGRect, _ corner: CGFloat) {
            context.addPath(CGPath(roundedRect: rect, cornerWidth: min(corner, rect.height / 2), cornerHeight: min(corner, rect.height / 2), transform: nil))
            context.setFillColor(gray: 1, alpha: 0.18)
            context.fillPath()
        }
        if share > 0 {
            cover(0.3, share)
            glass(list.fieldGlass.frame, list.fieldGlass.corner)
            context.saveGState()
            context.clip(to: list.scroll.frame)
            let seen = list.scroll.contentView.bounds
            context.translateBy(x: list.scroll.frame.minX - seen.minX, y: list.scroll.frame.minY - seen.minY)
            list.grid.draw(seen, in: context)
            context.restoreGState()
        }
        if folder.isOpen {
            cover(0.34, 1)
            glass(folder.panel.frame, folder.panel.corner)
            context.saveGState()
            context.translateBy(x: folder.panel.frame.minX, y: folder.panel.frame.minY)
            folder.draw(in: context)
            context.restoreGState()
        }
    }
}
