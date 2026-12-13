import CoreGraphics
import Testing
@testable import dock_utils

struct CloneSizeTests {
  @Test func readsSizesBesidePlacements() {
    let (config, _) = AppConfig.decode("""
      dock_clones_display_aaaa: bottom-end, size 40  # Studio Display
      dock_clones_display_bbbb: follow, size 64
      dock_clones_display_cccc: left
      dock_clones_display_dddd: right, size 500
      dock_clones_display_eeee: right, big
      """)
    #expect(config.cloneDisplays["aaaa"] == CloneDisplay(placement: .edge(.bottom, .end), name: "Studio Display", tileSize: 40))
    #expect(config.cloneDisplays["bbbb"] == CloneDisplay(placement: .followDock, tileSize: 64))
    #expect(config.cloneDisplays["cccc"]?.tileSize == nil)
    // Clamped to what the Dock allows.
    #expect(config.cloneDisplays["dddd"]?.tileSize == 128)
    #expect(config.cloneDisplays["eeee"] == nil)
  }

  @Test func writesSizesBack() {
    var config = AppConfig()
    config.cloneDisplays = [
      "aaaa": CloneDisplay(placement: .edge(.left, .start), name: "LG", tileSize: 36),
      "bbbb": CloneDisplay(placement: .followDock, tileSize: 72),
    ]
    let text = config.encode(updating: nil)
    #expect(text.contains("\ndock_clones_display_aaaa: left-start, size 36  # LG\n"))
    #expect(text.contains("\ndock_clones_display_bbbb: follow, size 72\n"))
    #expect(AppConfig.decode(text).config.cloneDisplays == config.cloneDisplays)
  }

  @Test func onlyFollowingAndUnsizedIsDefault() {
    #expect(CloneDisplay(placement: .followDock).isDefault)
    #expect(!CloneDisplay(placement: .followDock, tileSize: 40).isDefault)
    #expect(!CloneDisplay(placement: .off).isDefault)
  }
}
