import CoreGraphics
import Foundation

/// How many icons fit on one page for a display width, grid height, and text scale, ported from `HomeLayout.kt`.
/// All dimensions are in dp (multiply by `zoom` for window points).
struct HomeLayout: Equatable, Sendable {
    var columns: Int
    var rows: Int
    var iconSize: CGFloat
    var labelLines: Int

    var pageSize: Int { columns * rows }
    var shape: HomeShape { HomeShape(columns: columns, rows: rows) }
    var folderColumns: Int { columns >= 6 ? 4 : 3 }

    private static let labelLine: CGFloat = 17
    private static let cellSpace: CGFloat = 22

    static func forSize(width: CGFloat, gridHeight: CGFloat, fontScale: CGFloat = 1) -> HomeLayout {
        let scale = max(0.8, min(2.0, fontScale))
        let large = scale >= 1.3
        let columns: Int = switch width {
        case ..<480: large ? 3 : 4
        case ..<600: large ? 4 : 5
        case ..<840: large ? 5 : 6
        default: large ? 6 : 8
        }
        let iconSize = width < 600 ? IPhoneShape.icon : 64
        let lines = large ? 2 : 1
        let cell = iconSize + cellSpace + labelLine * scale * CGFloat(lines)
        let rawRows = cell > 0 ? Int(floor(gridHeight / cell)) : 1
        let rows = min(max(rawRows, 1), 7)
        return HomeLayout(columns: columns, rows: rows, iconSize: iconSize, labelLines: lines)
    }

    /// Two fingers on a trackpad slow down before lifting, so 10% of a page commits a page turn (from `HomeLayout.kt`).
    static let pageTurn: CGFloat = 0.1

    static func pageAfterScroll(startPage: Int, position: CGFloat, pageCount: Int) -> Int {
        let moved = position - CGFloat(startPage)
        let target: Int
        if moved > pageTurn { target = startPage + 1 }
        else if moved < -pageTurn { target = startPage - 1 }
        else { target = startPage }
        return min(max(target, 0), max(0, pageCount - 1))
    }
}

/// What happens if a dragged icon is dropped at the pointer's current cell.
enum HomeDropTarget: Equatable, Sendable {
    case insert(HomeSpot)
    case onto(String)
    case stay
}

/// Equal cells inside a grid or dock. Coordinates start at top-left (flipped).
struct HomeCellGrid: Equatable, Sendable {
    struct Hit: Equatable, Sendable {
        var cell: Int
        /// 0 at the leading edge of the cell, 1 at the trailing edge.
        var across: CGFloat
    }

    var columns: Int
    var rows: Int
    var width: CGFloat
    var height: CGFloat
    var rtl: Bool = false

    func at(x: CGFloat, y: CGFloat) -> Hit {
        guard width > 0, height > 0, columns > 0, rows > 0 else { return Hit(cell: 0, across: 0) }
        let rawX = rtl ? width - x : x
        let along = min(max(rawX / width * CGFloat(columns), 0), CGFloat(columns) - 0.001)
        let col = Int(floor(along))
        let row = min(max(Int(floor(y / height * CGFloat(rows))), 0), rows - 1)
        return Hit(cell: row * columns + col, across: along - CGFloat(col))
    }
}

/// In the dock the icons have no gaps. The middle half of an icon's cell joins the two into a folder; the outer quarters
/// insert before or after. On the pages `HomeView.target` decides.
func homeDockTarget(shown: [HomeItem], dragged: HomeItem, index: Int, across: CGFloat) -> HomeDropTarget {
    let from = shown.firstIndex { $0.key == dragged.key }
    let others = from != nil ? shown.count - 1 : shown.count
    let full = others >= HomeOrder.dockSize
    guard shown.indices.contains(index) else {
        if full || (from == shown.count - 1 && from != nil) { return .stay }
        return .insert(HomeSpot(area: .dock, index: others))
    }
    let under = shown[index]
    if under.key == dragged.key { return .stay }
    if case .app = dragged, (0.25...0.75).contains(across) { return .onto(under.key) }
    if full { return .stay }
    let before = (from != nil && from! < index) ? index - 1 : index
    let spot = across < 0.5 ? before : before + 1
    return spot == from ? .stay : .insert(HomeSpot(area: .dock, index: spot))
}
