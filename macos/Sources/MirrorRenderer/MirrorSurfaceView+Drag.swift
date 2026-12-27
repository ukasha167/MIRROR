import AppKit

/// Files of the Mac over the picture. Points are in the phone's pixels.
@MainActor
public protocol SurfaceDrops: AnyObject {
    /// False: nothing here takes them.
    func entered(_ files: [URL], at point: CGPoint) -> Bool
    func moved(to point: CGPoint)
    func left()
    func dropped(at point: CGPoint)
}

extension MirrorSurfaceView {
    public override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        let files = droppedFiles(sender)
        guard let drops, !files.isEmpty else { return [] }
        dropIsTaken = drops.entered(files, at: phonePoint(sender))
        return dropIsTaken ? .copy : []
    }

    public override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        guard dropIsTaken else { return [] }
        let point = phonePoint(sender)
        // AppKit repeats itself while the pointer rests.
        if point != lastDrop { drops?.moved(to: point) }
        lastDrop = point
        return .copy
    }

    public override func draggingExited(_ sender: (any NSDraggingInfo)?) {
        if dropIsTaken { drops?.left() }
        dropIsTaken = false
    }

    public override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        guard dropIsTaken, let drops else { return false }
        dropIsTaken = false
        onDropped(droppedFiles(sender), sender.draggingLocation)
        drops.dropped(at: phonePoint(sender))
        return true
    }

    private func phonePoint(_ sender: any NSDraggingInfo) -> CGPoint {
        guard let (x, y, _, _) = mappedPosition(sender.draggingLocation) else { return .zero }
        return CGPoint(x: CGFloat(x), y: CGFloat(y))
    }

    private func droppedFiles(_ sender: any NSDraggingInfo) -> [URL] {
        let objects = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])
        return objects as? [URL] ?? []
    }

    /// The finger of a drag. Nil: the corner of the display, where Mirror's app starts and takes drags.
    package func dragFinger(_ action: ScrcpyControlEncoder.TouchAction, at point: CGPoint?) {
        guard videoSize.width > 0, videoSize.height > 0 else { return }
        leaveHover()
        let point = point ?? CGPoint(x: 1, y: 1)
        onControl?(ScrcpyControlEncoder.injectTouch(
            action: action, pointerId: ScrcpyControlEncoder.fingerPointerId, x: Int32(point.x), y: Int32(point.y),
            screenWidth: UInt16(clamping: Int(videoSize.width.rounded())), screenHeight: UInt16(clamping: Int(videoSize.height.rounded())),
            pressure: action == .up ? 0 : 1, actionButton: 0, buttons: 0))
    }

    /// A drag took the finger of the click or the long press away. Nothing of it may reach the phone any more.
    package func fingerIsGone() {
        longPress?.steps.forEach { $0.cancel() }
        longPress = nil
        pressed = nil
    }
}
