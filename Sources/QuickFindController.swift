import AppKit

/// A window-modal sheet keeps typing and keyboard navigation out of the underlying workspace.
final class QuickFindController: NSViewController, NSSearchFieldDelegate, NSTableViewDataSource, NSTableViewDelegate {
    private let search = NSSearchField()
    private let table = NSTableView()
    private let empty = NSTextField(labelWithString: "No matching destinations. Try “dock” or “sources”.")
    private let open = NSButton(title: "Open", target: nil, action: #selector(accept))
    private var results = QuickFind.destinations
    private var choice: QuickFind.Destination?

    func present(on parent: NSWindow, sample: Bool, choose: @escaping (QuickFind.Destination) -> Void) {
        let responder = parent.firstResponder
        // An NSTextField borrows the window's field editor. Restore its owner and selection.
        let editor = responder as? NSTextView
        let field = editor?.isFieldEditor == true ? editor?.delegate as? NSTextField : nil
        let range = editor?.selectedRange()
        title = sample ? "Go to…  ·  Simulated data" : "Go to…"
        let sheet = NSPanel(contentViewController: self)
        sheet.styleMask = [.titled]
        sheet.initialFirstResponder = search
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { sheet.animationBehavior = .none }
        parent.beginSheet(sheet) { [weak parent] _ in
            if let choice = self.choice {
                choose(choice)
            } else if let parent, let target = field ?? responder {
                guard parent.makeFirstResponder(target), let range,
                      let restored = field?.currentEditor() as? NSTextView,
                      let length = restored.textStorage?.length, NSMaxRange(range) <= length else { return }
                restored.setSelectedRange(range)
            }
        }
        sheet.makeFirstResponder(search)
    }

    override func loadView() {
        let heading = NSTextField(labelWithString: title ?? "Go to…")
        heading.font = .preferredFont(forTextStyle: .headline)
        search.placeholderString = "Search destinations, like “fast port”"
        search.setAccessibilityLabel("Search destinations")
        search.setAccessibilityHelp("Use the arrow keys to select, Return to open, or Escape to cancel.")
        search.delegate = self
        search.controlSize = .large
        search.font = .preferredFont(forTextStyle: .title3)

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("destination"))
        table.addTableColumn(column)
        table.headerView = nil
        table.style = .inset
        table.rowHeight = 32
        table.allowsEmptySelection = false
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.doubleAction = #selector(accept)
        table.setAccessibilityLabel("Destinations")
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.documentView = table
        scroll.borderType = .bezelBorder
        empty.textColor = .secondaryLabelColor
        empty.translatesAutoresizingMaskIntoConstraints = false
        let list = NSView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        list.addSubview(scroll)
        list.addSubview(empty)

        let hint = NSTextField(labelWithString: "↑↓ Select a destination")
        hint.textColor = .secondaryLabelColor
        let cancel = NSButton(title: "Cancel", target: self, action: #selector(cancelOperation(_:)))
        cancel.keyEquivalent = "\u{1b}"
        open.target = self
        open.keyEquivalent = "\r"
        open.setAccessibilityLabel("Open selected destination")
        let buttons = NSStackView(views: [hint, NSView(), cancel, open])
        let stack = NSStackView(views: [heading, search, list, buttons])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.edgeInsets = NSEdgeInsets(top: 18, left: 20, bottom: 18, right: 20)
        view = stack
        NSLayoutConstraint.activate([
            list.widthAnchor.constraint(equalToConstant: 460),
            list.heightAnchor.constraint(equalToConstant: 210),
            scroll.topAnchor.constraint(equalTo: list.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: list.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: list.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: list.trailingAnchor),
            search.widthAnchor.constraint(equalTo: scroll.widthAnchor),
            buttons.widthAnchor.constraint(equalTo: scroll.widthAnchor),
            empty.centerXAnchor.constraint(equalTo: scroll.centerXAnchor),
            empty.centerYAnchor.constraint(equalTo: scroll.centerYAnchor)
        ])
        preferredContentSize = stack.fittingSize
        update()
    }

    func numberOfRows(in tableView: NSTableView) -> Int { results.count }
    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let item = results[row]
        let name = NSTextField(labelWithString: item.title)
        name.font = .systemFont(ofSize: NSFont.systemFontSize, weight: .medium)
        let path = NSTextField(labelWithString: item.destination.path)
        path.textColor = .secondaryLabelColor
        path.font = .preferredFont(forTextStyle: .callout)
        let line = NSStackView(views: [name, NSView(), path])
        line.setAccessibilityLabel(item.title + ", " + item.destination.path)
        return line
    }

    func controlTextDidChange(_ obj: Notification) { update() }
    private func update() {
        results = QuickFind.matches(search.stringValue)
        empty.isHidden = !results.isEmpty
        open.isEnabled = !results.isEmpty
        table.reloadData()
        select(0)
    }

    private func select(_ row: Int) {
        guard results.indices.contains(row) else { return }
        table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        table.scrollRowToVisible(row)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(moveDown(_:)): select(table.selectedRow + 1)
        case #selector(moveUp(_:)): select(table.selectedRow - 1)
        case #selector(insertNewline(_:)): accept()
        case #selector(cancelOperation(_:)): cancelOperation(nil)
        default: return false
        }
        return true
    }

    @objc private func accept() {
        guard results.indices.contains(table.selectedRow) else { return }
        choice = results[table.selectedRow].destination
        dismissSheet()
    }
    override func cancelOperation(_ sender: Any?) { dismissSheet() }
    private func dismissSheet() {
        if let sheet = view.window { sheet.sheetParent?.endSheet(sheet) }
    }
}
