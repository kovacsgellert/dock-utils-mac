import Foundation
import Testing
@testable import dock_utils

struct DockHidingPrefsTests {
  @Test func hiddenSettingsHideTheDock() {
    #expect(DockHidingPrefs.hidden.hidesDock)
    #expect(!DockHidingPrefs().hidesDock)
    #expect(!DockHidingPrefs(autohide: true, autohideDelay: nil).hidesDock)
    #expect(!DockHidingPrefs(autohide: false, autohideDelay: 1000).hidesDock)
    #expect(!DockHidingPrefs(autohide: true, autohideDelay: 0.5).hidesDock)
  }

  @Test func restoresUntouchedSettings() {
    let original = DockHidingPrefs(autohide: false, autohideDelay: nil)
    #expect(DockHidingPrefs.hidden.restored(to: original) == original)
    let autohider = DockHidingPrefs(autohide: true, autohideDelay: 0.2)
    #expect(DockHidingPrefs.hidden.restored(to: autohider) == autohider)
  }

  @Test func keepsSettingsChangedSinceHiding() {
    // Command+Option+D turned auto-hide off while the Dock was hidden: that
    // stays, the delay goes back.
    let original = DockHidingPrefs(autohide: true, autohideDelay: 0.2)
    let now = DockHidingPrefs(autohide: false, autohideDelay: 1000)
    #expect(now.restored(to: original) == DockHidingPrefs(autohide: false, autohideDelay: 0.2))
  }

  @Test func neverBacksUpAHiddenDock() {
    // Already hidden with no backup: the way back must still show the Dock.
    let backup = DockHidingPrefs.hidden.backup
    #expect(backup == DockHidingPrefs(autohide: true, autohideDelay: nil))
    #expect(!DockHidingPrefs.hidden.restored(to: backup).hidesDock)
    let plain = DockHidingPrefs(autohide: true, autohideDelay: 2)
    #expect(plain.backup == plain)
  }

  @Test func backupRoundTripsUnsetSettings() throws {
    for prefs in [DockHidingPrefs(), DockHidingPrefs(autohide: false, autohideDelay: nil), DockHidingPrefs(autohide: true, autohideDelay: 0.5)] {
      let data = try PropertyListEncoder().encode(prefs)
      #expect(try PropertyListDecoder().decode(DockHidingPrefs.self, from: data) == prefs)
    }
  }
}
