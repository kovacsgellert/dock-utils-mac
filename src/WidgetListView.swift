import Cocoa

/// Settings → Icons & Widgets: what goes after the clones' separator. One row per
/// widget with a checkbox; drag rows to reorder. Checked rows, top to
/// bottom, are the clones' order.
final class WidgetListView: NSView, NSTableViewDataSource, NSTableViewDelegate {
  /// The checked widgets, in order, after any change.
  var onChange: (([WidgetSlot]) -> Void)?
  var isEnabled = true {
    didSet { table.isEnabled = isEnabled; table.reloadData() }
  }

  private var rows: [(slot: WidgetSlot, on: Bool)] = []
  private let table = NSTableView()
  private static let rowType = NSPasteboard.PasteboardType("com.kovacsgellert.dock-utils.widget-row")
  private static let rowHeight: CGFloat = 30

  init(width: CGFloat) {
    super.init(frame: CGRect(x: 0, y: 0, width: width, height: Self.rowHeight * CGFloat(WidgetSlot.offered.count)))
    let column = NSTableColumn(identifier: .init("widget"))
    column.width = width
    table.addTableColumn(column)
    table.headerView = nil
    table.rowHeight = Self.rowHeight
    table.intercellSpacing = .zero
    table.backgroundColor = .clear
    table.style = .plain
    table.selectionHighlightStyle = .none
    table.focusRingType = .none
    table.dataSource = self
    table.delegate = self
    table.registerForDraggedTypes([Self.rowType])
    table.setDraggingSourceOperationMask(.move, forLocal: true)
    table.draggingDestinationFeedbackStyle = .gap
    table.frame = bounds
    table.autoresizingMask = [.width, .height]
    addSubview(table)
    translatesAutoresizingMaskIntoConstraints = false
    widthAnchor.constraint(equalToConstant: width).isActive = true
    heightAnchor.constraint(equalToConstant: bounds.height).isActive = true
  }

  @available(*, unavailable)
  required init?(coder _: NSCoder) { fatalError() }

  /// Checked widgets first, in their order, then the rest.
  func show(_ chosen: [WidgetSlot]) {
    let fresh = chosen.map { ($0, true) } + WidgetSlot.offered.filter { !chosen.contains($0) }.map { ($0, false) }
    guard fresh.map(\.0) != rows.map(\.slot) || fresh.map(\.1) != rows.map(\.on) else { return }
    rows = fresh
    table.reloadData()
  }

  private func changed() {
    onChange?(rows.filter(\.on).map(\.slot))
  }

  // MARK: Rows

  func numberOfRows(in _: NSTableView) -> Int { rows.count }

  func tableView(_: NSTableView, viewFor _: NSTableColumn?, row: Int) -> NSView? {
    let (slot, on) = rows[row]
    let check = NSButton(checkboxWithTitle: "", target: self, action: #selector(toggled(_:)))
    check.state = on ? .on : .off
    check.tag = row
    check.isEnabled = isEnabled
    let icon = NSImageView(image: NSImage(systemSymbolName: slot.symbol, accessibilityDescription: nil) ?? NSImage())
    icon.translatesAutoresizingMaskIntoConstraints = false
    icon.widthAnchor.constraint(equalToConstant: 20).isActive = true
    icon.heightAnchor.constraint(equalToConstant: 20).isActive = true
    let label = NSTextField(labelWithString: slot.label)
    label.font = .systemFont(ofSize: 13)
    label.textColor = isEnabled ? .labelColor : .disabledControlTextColor
    let handle = NSImageView(image: NSImage(systemSymbolName: "line.3.horizontal", accessibilityDescription: "Drag to reorder") ?? NSImage())
    handle.contentTintColor = .tertiaryLabelColor
    handle.toolTip = "Drag to reorder"
    let stack = NSStackView(views: [check, icon, label, NSView(), handle])
    stack.orientation = .horizontal
    stack.alignment = .centerY
    stack.spacing = 8
    return stack
  }

  @objc private func toggled(_ sender: NSButton) {
    guard rows.indices.contains(sender.tag) else { return }
    rows[sender.tag].on = sender.state == .on
    changed()
  }

  // MARK: Reordering

  func tableView(_: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
    guard isEnabled else { return nil }
    let item = NSPasteboardItem()
    item.setString("\(row)", forType: Self.rowType)
    return item
  }

  func tableView(_: NSTableView, validateDrop _: NSDraggingInfo, proposedRow _: Int, proposedDropOperation op: NSTableView.DropOperation) -> NSDragOperation {
    op == .above ? .move : []
  }

  func tableView(_: NSTableView, acceptDrop info: NSDraggingInfo, row: Int, dropOperation _: NSTableView.DropOperation) -> Bool {
    guard let raw = info.draggingPasteboard.pasteboardItems?.first?.string(forType: Self.rowType),
          let from = Int(raw), rows.indices.contains(from) else { return false }
    let moved = rows.remove(at: from)
    rows.insert(moved, at: from < row ? row - 1 : row)
    table.reloadData()
    changed()
    return true
  }
}
