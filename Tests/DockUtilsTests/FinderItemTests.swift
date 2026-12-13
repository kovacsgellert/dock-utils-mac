import Foundation
import Testing
@testable import dock_utils

struct FinderItemTests {
  private func item(_ kind: DockItemKind, _ path: String? = nil) -> DockItem {
    DockItem(kind: kind, title: path.map { URL(fileURLWithPath: $0).deletingPathExtension().lastPathComponent } ?? "",
             url: path.map { URL(fileURLWithPath: $0) }, isRunning: kind == .app, badge: nil, frame: .zero, element: nil)
  }

  private let finder = "/System/Library/CoreServices/Finder.app"

  @Test func dropsFinderAndRenumbers() {
    let snapshot = DockSnapshot(items: [item(.app, finder), item(.app, "/Applications/Safari.app"), item(.separator), item(.trash)])
    let out = snapshot.withoutFinder()
    #expect(out.items.map(\.title) == ["Safari", "", ""])
    #expect(out.runningApps.map(\.title) == ["Safari"])
    #expect(out.runningApps.first?.index == 1)
  }

  @Test func noLeadingSeparatorWhenFinderWasAlone() {
    let snapshot = DockSnapshot(items: [item(.app, finder), item(.separator), item(.folder, "/Users/me/Downloads"), item(.trash)])
    #expect(snapshot.withoutFinder().items.map(\.kind) == [.folder, .trash])
  }

  @Test func keepsAnAppNamedFinderElsewhere() {
    let snapshot = DockSnapshot(items: [item(.app, "/Applications/Finder.app")])
    #expect(snapshot.withoutFinder() == snapshot)
  }
}
