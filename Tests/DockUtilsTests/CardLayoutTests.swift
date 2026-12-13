import CoreGraphics
import Testing
@testable import dock_utils

struct CardLayoutTests {
  private func app(_ title: String, running: Bool) -> DockItem {
    DockItem(kind: .app, title: title, url: nil, isRunning: running, badge: nil, frame: .zero, element: nil)
  }

  let screen = CGRect(x: 0, y: 0, width: 1600, height: 1000)
  var items: [DockItem] { [app("Finder", running: true), app("Notes", running: false), .separator, .trash] }

  @Test func runningAppsGetLongerCardsAlongABottomClone() {
    let prefs = DockPrefs(edge: .bottom, tileSize: 48)
    let plain = DockCloneLayout(items: items, prefs: prefs, screen: screen)
    let cards = DockCloneLayout(items: items, prefs: prefs, screen: screen, cards: CardStyle(titles: false))
    let named = DockCloneLayout(items: items, prefs: prefs, screen: screen, cards: CardStyle(titles: true))
    #expect(cards.itemRects[0].width > plain.itemRects[0].width)
    #expect(named.itemRects[0].width > cards.itemRects[0].width)
    // Apps that aren't running have no number: no card.
    #expect(cards.itemRects[1].width == plain.itemRects[1].width)
    #expect(cards.frame.height == plain.frame.height)
    // The icon leads its card.
    let icon = cards.iconRect(in: cards.itemRects[0], item: items[0])
    #expect(icon.minX < cards.itemRects[0].midX)
  }

  @Test func sideClonesStackTheNumberBelowTheIconWithoutNames() {
    let prefs = DockPrefs(edge: .right, tileSize: 48)
    let plain = DockCloneLayout(items: items, prefs: prefs, screen: screen)
    let cards = DockCloneLayout(items: items, prefs: prefs, screen: screen, cards: CardStyle(titles: false))
    let named = DockCloneLayout(items: items, prefs: prefs, screen: screen, cards: CardStyle(titles: true))
    // As thick as without cards; running apps taller, names or not.
    #expect(cards.frame.width == plain.frame.width)
    #expect(cards.itemRects[0].height > plain.itemRects[0].height)
    #expect(named.itemRects == cards.itemRects)
    #expect(cards.itemRects[1].height == plain.itemRects[1].height)
    // The icon at the card's top, centered across.
    let icon = cards.iconRect(in: cards.itemRects[0], item: items[0])
    #expect(icon.midX == cards.itemRects[0].midX)
    #expect(icon.midY > cards.itemRects[0].midY)
  }

  @MainActor @Test func numbersFollowTheShortcuts() {
    let many = [app("Notes", running: false), .separator] + (1...11).map { app("\($0)", running: true) }
    let numbers = DockClonePanel.numbers(many)
    #expect(numbers[0] == nil && numbers[1] == nil)
    #expect(Array(numbers[2...]) == [1, 2, 3, 4, 5, 6, 7, 8, 9, 0, nil])
  }
}
