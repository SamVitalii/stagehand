import Foundation

/// Small helpers for Ableton's XML, where almost every value is `<Name Value="…" />`.
extension XMLElement {
    func child(_ name: String) -> XMLElement? {
        children?.first { $0.kind == .element && $0.name == name } as? XMLElement
    }

    var childElements: [XMLElement] {
        children?.compactMap { $0 as? XMLElement } ?? []
    }

    /// Follows a slash-separated path of child names: `"DeviceChain/Mixer/Volume"`.
    func at(_ path: String) -> XMLElement? {
        path.split(separator: "/").reduce(Optional(self)) { $0?.child(String($1)) }
    }

    func require(_ path: String) throws -> XMLElement {
        guard let e = at(path) else { throw BuildError.template("missing <\(path)> under <\(name ?? "?")>") }
        return e
    }

    func attr(_ name: String) -> String? { attribute(forName: name)?.stringValue }

    func setAttr(_ name: String, _ value: String) {
        if let a = attribute(forName: name) { a.stringValue = value }
        else { addAttribute(XMLNode.attribute(withName: name, stringValue: value) as! XMLNode) }
    }

    /// The `Value` attribute of the element at `path` (or of this element when `path` is empty).
    func value(_ path: String = "") -> String? {
        (path.isEmpty ? self : at(path))?.attr("Value")
    }

    func setValue(_ path: String, _ value: String) throws {
        try require(path).setAttr("Value", value)
    }

    /// Every descendant element, depth first.
    func descendants() -> [XMLElement] {
        var result: [XMLElement] = []
        var stack = childElements.reversed() as [XMLElement]
        while let e = stack.popLast() {
            result.append(e)
            stack.append(contentsOf: e.childElements.reversed())
        }
        return result
    }

    func removeAllChildElements() {
        for (i, node) in (children ?? []).enumerated().reversed() where node.kind == .element { removeChild(at: i) }
    }

    func deepCopy() -> XMLElement { copy() as! XMLElement }
}

/// Formats numbers the way Live writes them: integers without a decimal point.
func liveNumber(_ x: Double) -> String {
    if x == x.rounded(), abs(x) < 1e15 { return String(Int64(x)) }
    return String(x)
}

public enum BuildError: Error, CustomStringConvertible {
    case template(String)
    case audio(String)
    case invalid([String])
    case unresolved([Stem])

    public var description: String {
        switch self {
        case .template(let m): return "template: \(m)"
        case .audio(let m): return "audio: \(m)"
        case .invalid(let ms): return "generated set failed its checks:\n" + ms.map { "  - \($0)" }.joined(separator: "\n")
        case .unresolved(let stems):
            return "\(stems.count) stem(s) match no rule:\n" + stems.map { "  - \($0.relativePath)" }.joined(separator: "\n")
                + "\nrun `als-gen check --ask`, or pass --unmatched off|skip"
        }
    }
}
