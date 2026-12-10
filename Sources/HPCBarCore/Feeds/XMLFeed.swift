import Foundation

/// The items of an RSS or Atom document, read with Foundation's parser.
///
/// Each item is its child elements by name, with their text. An element without text but with
/// an `href` attribute, as Atom writes its links, has the address as its text.
struct XMLFeed {
    var items: [[String: String]]

    /// - Parameters:
    ///   - root: the document element, `rss` or `feed`; anything else is not a feed.
    ///   - item: the element that holds one item, `item` or `entry`.
    init(_ document: Data, root: String, item: String) throws {
        let reader = Reader(root: root, item: item)
        let parser = XMLParser(data: document)
        parser.delegate = reader
        guard parser.parse(), reader.sawRoot else {
            throw FeedError(message: String(localized: "The feed is not valid XML"))
        }
        items = reader.items
    }

    private final class Reader: NSObject, XMLParserDelegate {
        let root: String
        let item: String
        var sawRoot = false
        var items: [[String: String]] = []
        private var depth = 0
        private var current: [String: String]?
        private var field: String?
        private var text = ""

        init(root: String, item: String) {
            self.root = root
            self.item = item
        }

        func parser(
            _ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?,
            attributes: [String: String]
        ) {
            depth += 1
            if depth == 1 {
                guard name == root else { return parser.abortParsing() }
                sawRoot = true
            } else if name == item, current == nil {
                current = [:]
            } else if current != nil, field == nil {
                field = name
                text = attributes["href"] ?? ""
            }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            if field != nil { text += string }
        }

        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            depth -= 1
            if name == field {
                current?[name] = text.trimmingCharacters(in: .whitespacesAndNewlines)
                field = nil
            } else if name == item, let finished = current, field == nil {
                items.append(finished)
                current = nil
            }
        }
    }
}

/// The text of an HTML fragment: tags removed, one line per paragraph or list item.
func plainText(html: String) -> String {
    var text = html.replacing(#/<(br|/p|/li|/div|/h[1-6]|/tr)\b[^>]*>/#.ignoresCase(), with: "\n")
    text = text.replacing(#/<[^>]*>/#, with: "")
    let entities = [
        ("&nbsp;", " "), ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#34;", "\""), ("&#39;", "'"),
        ("&amp;", "&"),
    ]
    for (entity, character) in entities {
        text = text.replacing(entity, with: character)
    }
    return text.split(whereSeparator: \.isNewline)
        .map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
        .filter { !$0.isEmpty }
        .joined(separator: "\n")
}
