import AppKit

/// Every item on a pasteboard, with every type it was offered in.
struct PasteboardSnapshot: Equatable {
    let items: [[NSPasteboard.PasteboardType: Data]]
}

@MainActor
struct ClipboardService {
    var pasteboard = NSPasteboard.general

    var changeCount: Int { pasteboard.changeCount }

    func save() -> PasteboardSnapshot {
        PasteboardSnapshot(items: (pasteboard.pasteboardItems ?? []).map { item in
            var contents: [NSPasteboard.PasteboardType: Data] = [:]
            for type in item.types { contents[type] = item.data(forType: type) }
            return contents
        })
    }

    /// Returns the change count after writing, or `nil` if the write failed.
    func write(_ text: String) -> Int? {
        pasteboard.clearContents()
        return pasteboard.setString(text, forType: .string) ? pasteboard.changeCount : nil
    }

    /// Does nothing if anything else has written since `count`, so a newer copy is never overwritten.
    @discardableResult
    func restore(_ snapshot: PasteboardSnapshot, ifUnchangedSince count: Int) -> Bool {
        guard pasteboard.changeCount == count else { return false }
        pasteboard.clearContents()
        let items = snapshot.items.map { contents in
            let item = NSPasteboardItem()
            for (type, data) in contents { item.setData(data, forType: type) }
            return item
        }
        if !items.isEmpty { pasteboard.writeObjects(items) }
        return true
    }
}
