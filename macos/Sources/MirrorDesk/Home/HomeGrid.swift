import Foundation

/// How many places a page has. The user's places belong to one shape.
struct HomeShape: Equatable, Hashable, Sendable {
    var columns: Int
    var rows: Int
    var size: Int { max(1, columns * rows) }
}

/// Where the icons of the pages are. Each has a place of its own, counted over all pages, and places may be free. In
/// a window with other columns, or too few rows, the icons follow each other without gaps, in the same order.
extension HomeOrder {
    /// The place of each item of `grid`, in the same order. An item that has none yet gets the first free one.
    func places(in wanted: HomeShape) -> [Int] {
        var taken = Set<Int>()
        var found = fixedPlaces(in: wanted).map { place -> Int? in
            place.flatMap { taken.insert($0).inserted ? $0 : nil }
        }
        var free = 0
        for index in found.indices where found[index] == nil {
            while taken.contains(free) { free += 1 }
            taken.insert(free)
            found[index] = free
        }
        return found.compactMap(\.self)
    }

    private func fixedPlaces(in wanted: HomeShape) -> [Int?] {
        let none = [Int?](repeating: nil, count: grid.count)
        guard let shape, shape.columns == wanted.columns else { return none }
        let places = grid.map { slots[$0.key] }
        guard places.allSatisfy({ $0.map { $0 % shape.size < wanted.size } ?? true }) else { return none }
        return places.map { $0.map { $0 / shape.size * wanted.size + $0 % shape.size } }
    }

    /// The same Home, with every icon tied to the place where it is seen now.
    func fixed(in wanted: HomeShape) -> HomeOrder {
        HomeOrder(dock: dock, at: Dictionary(uniqueKeysWithValues: zip(places(in: wanted), grid)), wanted)
    }

    private init(dock: [HomeItem], at places: [Int: HomeItem], _ shape: HomeShape) {
        self.init(dock: dock)
        for (place, item) in places.sorted(by: { $0.key < $1.key }) {
            grid.append(item)
            slots[item.key] = place
        }
        self.shape = shape
    }

    func item(at place: Int, in shape: HomeShape) -> HomeItem? {
        places(in: shape).firstIndex(of: place).map { grid[$0] }
    }

    func place(of key: String, in shape: HomeShape) -> Int? {
        grid.firstIndex { $0.key == key }.map { places(in: shape)[$0] }
    }

    /// Puts an item that is not on Home at a place. What is there gives way. `origin`: where the item was before. Icons
    /// between there and here close up, as in a list. Otherwise they move to the nearest gap of the page, or on to the
    /// next pages when there is none.
    func putting(_ item: HomeItem, at place: Int, from origin: Int? = nil, in shape: HomeShape) -> HomeOrder {
        var all = Dictionary(uniqueKeysWithValues: zip(places(in: shape), grid))
        if all[place] != nil {
            let gap = Self.gap(for: place, from: origin, in: all, shape)
            let step = gap < place ? 1 : -1
            for free in stride(from: gap, to: place, by: step) { all[free] = all[free + step] }
        }
        all[place] = item
        return HomeOrder(dock: dock, at: all, shape)
    }

    private static func gap(for place: Int, from origin: Int?, in all: [Int: HomeItem], _ shape: HomeShape) -> Int {
        let page = place / shape.size * shape.size
        if let origin, origin / shape.size == place / shape.size, all[origin] == nil,
           (min(origin, place)...max(origin, place)).allSatisfy({ $0 == origin || all[$0] != nil }) { return origin }
        let before = (page..<place).last { all[$0] == nil }
        let after = (place + 1..<max(place + 1, page + shape.size)).first { all[$0] == nil }
        switch (before, after) {
        case (let before?, let after?): return place - before <= after - place ? before : after
        case (let one?, nil), (nil, let one?): return one
        case (nil, nil):
            var free = page + shape.size
            while all[free] != nil { free += 1 }
            return free
        }
    }

    /// The first free place, from this one on.
    func freePlace(from start: Int, in shape: HomeShape) -> Int {
        let taken = Set(places(in: shape))
        var place = start
        while taken.contains(place) { place += 1 }
        return place
    }

    /// A page without icons goes, and the next ones move up.
    func withoutEmptyPages(in shape: HomeShape) -> HomeOrder {
        let places = places(in: shape)
        let pages = Set(places.map { $0 / shape.size }).sorted()
        let numbers = Dictionary(uniqueKeysWithValues: pages.enumerated().map { ($1, $0) })
        let moved = places.map { numbers[$0 / shape.size, default: 0] * shape.size + $0 % shape.size }
        return HomeOrder(dock: dock, at: Dictionary(uniqueKeysWithValues: zip(moved, grid)), shape)
    }

    func pageCount(in shape: HomeShape) -> Int { (places(in: shape).max() ?? 0) / shape.size + 1 }
}
