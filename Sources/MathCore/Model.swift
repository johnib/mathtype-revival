/// One character in a slot.
public struct Char: Equatable, Sendable {
    public var scalar: Unicode.Scalar
    /// nil means the Math style: the style comes from `AutoStyle`.
    public var style: Style?
    /// nil means the size of the slot.
    public var size: SizeRole?

    public init(_ scalar: Unicode.Scalar, style: Style? = nil, size: SizeRole? = nil) {
        self.scalar = scalar
        self.style = style
        self.size = size
    }
}

extension Char: Codable {
    private enum CodingKeys: String, CodingKey { case ch, style, size }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let s = try c.decode(String.self, forKey: .ch)
        guard s.unicodeScalars.count == 1, let scalar = s.unicodeScalars.first else {
            throw DecodingError.dataCorruptedError(forKey: .ch, in: c,
                                                   debugDescription: "ch must be one Unicode scalar")
        }
        self.scalar = scalar
        style = try c.decodeIfPresent(Style.self, forKey: .style)
        size = try c.decodeIfPresent(SizeRole.self, forKey: .size)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(String(Character(scalar)), forKey: .ch)
        try c.encodeIfPresent(style, forKey: .style)
        try c.encodeIfPresent(size, forKey: .size)
    }
}

/// An element of a slot. Templates and spaces come in M2 and later.
public enum Item: Equatable, Sendable {
    case char(Char)

    public var char: Char? {
        switch self { case .char(let c): c }
    }
}

extension Item: Codable {
    private enum CodingKeys: String, CodingKey { case char }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if c.contains(.char) {
            self = .char(try c.decode(Char.self, forKey: .char))
        } else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath,
                                                    debugDescription: "unknown item kind"))
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .char(let ch): try c.encode(ch, forKey: .char)
        }
    }
}

/// A row of items with one size role.
public struct Slot: Equatable, Codable, Sendable {
    public var items: [Item]
    public var size: SizeRole

    public init(items: [Item] = [], size: SizeRole = .full) {
        self.items = items
        self.size = size
    }

    /// A slot of Math-style characters, e.g. `Slot(text: "sinx")`.
    public init(text: String, size: SizeRole = .full) {
        self.init(items: text.unicodeScalars.map { .char(Char($0)) }, size: size)
    }
}

/// An equation document.
public struct Equation: Equatable, Sendable {
    /// Version of the JSON format. Bump it when the encoding changes.
    public static let currentFormatVersion = 1

    public var formatVersion: Int
    public var root: Slot

    public init(root: Slot = Slot(), formatVersion: Int = Equation.currentFormatVersion) {
        self.formatVersion = formatVersion
        self.root = root
    }

    /// The slot at `path`, or nil if the path does not exist.
    public func slot(at path: SlotPath) -> Slot? {
        path.steps.isEmpty ? root : nil // No templates before M2.
    }

    /// Runs `body` on the slot at `path`. Returns false if the path does not exist.
    @discardableResult
    public mutating func modifySlot(at path: SlotPath, _ body: (inout Slot) -> Void) -> Bool {
        guard path.steps.isEmpty else { return false }
        body(&root)
        return true
    }
}

extension Equation: Codable {
    private enum CodingKeys: String, CodingKey { case formatVersion, root }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        formatVersion = try c.decode(Int.self, forKey: .formatVersion)
        root = try c.decodeIfPresent(Slot.self, forKey: .root) ?? Slot()
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(formatVersion, forKey: .formatVersion)
        try c.encode(root, forKey: .root)
    }
}
