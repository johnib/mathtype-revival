// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import MathCore
import MathLayout

/// The font of one style in Define Styles: a family and its face.
public struct StyleFont: Hashable, Codable, Sendable {
    public var family: String
    public var bold: Bool
    public var italic: Bool

    public init(_ family: String, bold: Bool = false, italic: Bool = false) {
        self.family = family
        self.bold = bold
        self.italic = italic
    }
}

/// The 30 Define Spacing dimensions, in the dialog's order, with the factory
/// values (docs/reference/mathtype6-mac-ui.md section 6, from the 6.x factory file).
/// Values are percent of the Full size unless the label says "of normal".
public enum SpacingDimension: String, CaseIterable, Codable, Sendable {
    case lineSpacing, matrixRowSpacing, matrixColumnSpacing, superscriptHeight, subscriptDepth,
         subSupGap, limitHeight, limitDepth, limitLineSpacing, numeratorHeight, denominatorDepth,
         fractionBarOverhang, fractionBarThickness, subfractionBarThickness, fractionGap,
         fenceOverhang, operatorSpacing, nonOperatorSpacing, characterWidth, minimumGap,
         radicalGapVertical, radicalGapHorizontal, radicalWidth, embellishmentGap, primeHeight,
         boxStrokeThickness, strikeThroughThickness, matrixLineThickness, radicalStrokeThickness,
         horizontalFenceGap

    public var label: String {
        switch self {
        case .lineSpacing: "Line spacing"
        case .matrixRowSpacing: "Matrix row spacing"
        case .matrixColumnSpacing: "Matrix column spacing"
        case .superscriptHeight: "Superscript height"
        case .subscriptDepth: "Subscript depth"
        case .subSupGap: "Sub/superscript gap"
        case .limitHeight: "Limit height"
        case .limitDepth: "Limit depth"
        case .limitLineSpacing: "Limit line spacing"
        case .numeratorHeight: "Numerator height"
        case .denominatorDepth: "Denominator depth"
        case .fractionBarOverhang: "Fraction bar overhang"
        case .fractionBarThickness: "Fraction bar thickness"
        case .subfractionBarThickness: "Subfraction bar thickness"
        case .fractionGap: "Fraction gap"
        case .fenceOverhang: "Fence overhang"
        case .operatorSpacing: "Operator spacing (of normal)"
        case .nonOperatorSpacing: "Non-operator spacing (of normal)"
        case .characterWidth: "Character width"
        case .minimumGap: "Minimum gap"
        case .radicalGapVertical: "Radical gap, vertical"
        case .radicalGapHorizontal: "Radical gap, horizontal"
        case .radicalWidth: "Radical width"
        case .embellishmentGap: "Embellishment gap"
        case .primeHeight: "Prime height"
        case .boxStrokeThickness: "Box stroke thickness"
        case .strikeThroughThickness: "Strike-through thickness"
        case .matrixLineThickness: "Matrix line thickness"
        case .radicalStrokeThickness: "Radical stroke thickness"
        case .horizontalFenceGap: "Horizontal fence gap"
        }
    }

    public var factoryValue: Double {
        switch self {
        case .lineSpacing, .matrixRowSpacing: 150
        case .matrixColumnSpacing, .limitDepth, .limitLineSpacing, .denominatorDepth,
             .operatorSpacing, .nonOperatorSpacing, .radicalWidth: 100
        case .superscriptHeight, .primeHeight: 45
        case .subscriptDepth, .limitHeight: 25
        case .subSupGap, .fractionBarOverhang, .fractionGap, .fenceOverhang, .minimumGap,
             .radicalGapHorizontal: 8
        case .numeratorHeight: 35
        case .fractionBarThickness, .boxStrokeThickness, .strikeThroughThickness,
             .matrixLineThickness, .radicalStrokeThickness: 5
        case .subfractionBarThickness: 2.5
        case .characterWidth: 0
        case .radicalGapVertical: 17
        case .embellishmentGap: 12.5
        case .horizontalFenceGap: 10
        }
    }
}

/// Define Styles, Define Sizes and Define Spacing values, kept in user defaults.
/// The layout reads them through `layout`.
@MainActor
public final class EditorSettings {
    public static let shared = EditorSettings()

    /// Styles in Define Styles order.
    public static let styleOrder: [Style] = [.text, .function, .variable, .lcGreek, .ucGreek, .symbol,
                                             .vectorMatrix, .number, .extraMath, .user1, .user2]

    /// Mac defaults (Define Styles, Mac 5.x picture); Extra Math is STIX Two Math in place of MT Extra.
    nonisolated public static let factoryStyles: [Style: StyleFont] = [
        .text: StyleFont("Times"), .function: StyleFont("Times"), .variable: StyleFont("Times", italic: true),
        .lcGreek: StyleFont("Symbol", italic: true), .ucGreek: StyleFont("Symbol"), .symbol: StyleFont("Symbol"),
        .vectorMatrix: StyleFont("Times", bold: true), .number: StyleFont("Times"),
        .extraMath: StyleFont("STIX Two Math"), .user1: StyleFont("Courier"), .user2: StyleFont("Times"),
    ]

    /// Font families for the popups: the installed ones plus the factory families
    /// (macOS 27 lists Times and Courier under neither name, but they load).
    public static var fontFamilies: [String] {
        let all = Set(NSFontManager.shared.availableFontFamilies).union(factoryStyles.values.map(\.family))
        return all.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    public static let factorySizes = SizeTable()

    public static var factorySpacing: [SpacingDimension: Double] {
        Dictionary(uniqueKeysWithValues: SpacingDimension.allCases.map { ($0, $0.factoryValue) })
    }

    static let stylesKey = "MTRDefineStyles"
    static let sizesKey = "MTRDefineSizes"
    static let spacingKey = "MTRDefineSpacing"
    static let zoomKey = "MTRZoom"
    static let functionsKey = "MTRFunctionsRecognized"
    static let fenceDefaultsKey = "MTRFenceDefaults"
    static let workspaceKey = "MTRWorkspace"
    static let selectedTabKey = "MTRSelectedTab"

    /// View > Zoom: 200% until the user picks another (the reference pictures show 200%).
    public static let defaultZoom: CGFloat = 2
    /// View > Zoom > Other… accepts 25% to 800% (docs/reference/mathtype6-mac-ui.md section 1).
    public static let zoomRange: ClosedRange<CGFloat> = 0.25...8

    public let defaults: UserDefaults
    public private(set) var styles: [Style: StyleFont]
    public private(set) var sizes: SizeTable
    public private(set) var spacing: [SpacingDimension: Double]
    /// The equation zoom (1 = 100%), kept in user defaults.
    public private(set) var zoom: CGFloat
    /// The toolbar parts and the ruler that View shows, kept in user defaults (#159).
    public private(set) var workspace = Workspace()
    /// Called after a dialog changes a table.
    public var onChange: (() -> Void)?

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        styles = Self.factoryStyles
        sizes = Self.factorySizes
        spacing = Self.factorySpacing
        zoom = Self.defaultZoom
        load()
    }

    /// What View shows: each toolbar part, the whole toolbar, the ruler.
    public struct Workspace: Codable, Equatable, Sendable {
        public var parts: Set<ToolbarPart> = Set(ToolbarPart.allCases)
        public var toolbar = true
        public var ruler = true
        /// View > Show All and View > Show Nesting (#220); off by default.
        public var showAll = false
        public var showNesting = false
        public init() {}

        private enum CodingKeys: String, CodingKey { case parts, toolbar, ruler, showAll, showNesting }

        /// A key that an older version did not write keeps its default.
        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            parts = try c.decodeIfPresent(Set<ToolbarPart>.self, forKey: .parts) ?? Set(ToolbarPart.allCases)
            toolbar = try c.decodeIfPresent(Bool.self, forKey: .toolbar) ?? true
            ruler = try c.decodeIfPresent(Bool.self, forKey: .ruler) ?? true
            showAll = try c.decodeIfPresent(Bool.self, forKey: .showAll) ?? false
            showNesting = try c.decodeIfPresent(Bool.self, forKey: .showNesting) ?? false
        }
    }

    /// The tab of the tabbed bars in front (0 = Algebra), kept for the next equation (#172).
    public private(set) var selectedTab = 0

    public func setSelectedTab(_ index: Int) {
        selectedTab = max(0, index)
        defaults.set(selectedTab, forKey: Self.selectedTabKey)
    }

    public func setWorkspace(_ new: Workspace) {
        workspace = new
        defaults.set(try? JSONEncoder().encode(new), forKey: Self.workspaceKey)
    }

    /// The styles, sizes and spacing kept for new equations (Preferences > Equation Preferences >
    /// Load from Preferences for New Equations). A new editor window starts from them, so a
    /// Define dialog change with "Use for new equations" off stays with its equation only.
    public func reloadSaved() {
        styles = Self.factoryStyles
        sizes = Self.factorySizes
        spacing = Self.factorySpacing
        load()
        onChange?()
    }

    /// The styles for new equations: the factory ones with the saved Define Styles.
    public var stylesForNewEquations: [Style: StyleFont] {
        var out = Self.factoryStyles
        if let data = defaults.data(forKey: Self.stylesKey),
           let d = try? JSONDecoder().decode([String: StyleFont].self, from: data) {
            for (k, v) in d { if let st = Style(rawValue: k) { out[st] = v } }
        }
        return out
    }

    /// The equation's own styles for its payload (#429): nil when they are the styles for new
    /// equations.
    public var equationStyles: [String: StyleDefinition]? {
        guard styles != stylesForNewEquations else { return nil }
        return Dictionary(uniqueKeysWithValues: styles.map {
            ($0.key.rawValue, StyleDefinition($0.value.family, bold: $0.value.bold, italic: $0.value.italic))
        })
    }

    /// The sizes for new equations: the factory ones with the saved Define Sizes.
    public var sizesForNewEquations: SizeTable {
        var out = Self.factorySizes
        if let data = defaults.data(forKey: Self.sizesKey), let d = try? JSONDecoder().decode(Stored.self, from: data) {
            if let f = d.full { out.fullPoints = f }
            for (k, v) in d.percent ?? [:] { if let r = SizeRole(rawValue: k) { out.percent[r] = v } }
            if let i = d.increment { out.increment = i }
        }
        return out
    }

    /// The spacing for new equations: the factory values with the saved Define Spacing.
    public var spacingForNewEquations: [SpacingDimension: Double] {
        var out = Self.factorySpacing
        if let data = defaults.data(forKey: Self.spacingKey),
           let d = try? JSONDecoder().decode([String: Double].self, from: data) {
            for (k, v) in d { if let sd = SpacingDimension(rawValue: k) { out[sd] = v } }
        }
        return out
    }

    /// The equation's own sizes for its payload (#436): nil when they are the sizes for new equations.
    public var equationSizes: SizeDefinition? {
        guard sizes != sizesForNewEquations else { return nil }
        return SizeDefinition(full: sizes.fullPoints,
                              percent: Dictionary(uniqueKeysWithValues: sizes.percent.map { ($0.key.rawValue, $0.value) }),
                              increment: sizes.increment)
    }

    /// The equation's own spacing for its payload (#436): nil when it is the spacing for new equations.
    public var equationSpacing: [String: Double]? {
        guard spacing != spacingForNewEquations else { return nil }
        return Dictionary(uniqueKeysWithValues: spacing.map { ($0.key.rawValue, $0.value) })
    }

    /// An equation opened again: its own sizes and spacing, for it only (#436).
    public func applyEquationSizes(_ own: SizeDefinition?, spacing ownSpacing: [String: Double]?) {
        if let own {
            var t = sizes
            t.fullPoints = own.full
            for (k, v) in own.percent { if let r = SizeRole(rawValue: k) { t.percent[r] = v } }
            t.increment = own.increment
            setSizes(t, forNewEquations: false)
        }
        if let ownSpacing {
            var new = spacing
            for (k, v) in ownSpacing { if let sd = SpacingDimension(rawValue: k) { new[sd] = v } }
            setSpacing(new, forNewEquations: false)
        }
    }

    /// An equation opened again: its own styles, for it only (#429).
    public func applyEquationStyles(_ own: [String: StyleDefinition]) {
        var new: [Style: StyleFont] = [:]
        for (k, v) in own { if let st = Style(rawValue: k) { new[st] = StyleFont(v.family, bold: v.bold, italic: v.italic) } }
        setStyles(styles.merging(new) { $1 }, forNewEquations: false)
    }

    /// Factory styles, sizes and spacing for the current equation, not saved
    /// (Preferences > Equation Preferences > Load from Default Settings).
    public func loadFactory() {
        styles = Self.factoryStyles
        sizes = Self.factorySizes
        spacing = Self.factorySpacing
        onChange?()
    }

    /// Keeps the current styles, sizes and spacing for new equations
    /// (Preferences > Equation Preferences > Save to Preferences for New Equations).
    public func saveForNewEquations() { save([.styles, .sizes, .spacing]) }

    // MARK: Preferences > Equation Preferences > Load from File… / Save to File… (#222)

    /// An equation preferences file: this app's JSON of the styles, sizes and spacing (not the
    /// MathType .eqp format). Extension `mtrprefs`.
    public static let preferencesFileExtension = "mtrprefs"

    struct PreferencesFile: Codable {
        static let formatName = "MathTypeRevival.EquationPreferences"
        var format = formatName
        var version = 1
        var styles: [String: StyleFont]
        var sizes: Stored
        var spacing: [String: Double]
    }

    public enum PreferencesFileError: Error, Equatable { case notAPreferencesFile }

    /// The current styles, sizes and spacing as a preferences file.
    public func preferencesFileData() throws -> Data {
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys, .prettyPrinted]
        let file = PreferencesFile(
            styles: Dictionary(uniqueKeysWithValues: styles.map { ($0.key.rawValue, $0.value) }),
            sizes: Stored(full: sizes.fullPoints,
                          percent: Dictionary(uniqueKeysWithValues: sizes.percent.map { ($0.key.rawValue, $0.value) }),
                          increment: sizes.increment),
            spacing: Dictionary(uniqueKeysWithValues: spacing.map { ($0.key.rawValue, $0.value) }))
        return try enc.encode(file)
    }

    /// Loads a preferences file into this equation and, when `forNewEquations`, into the
    /// preferences for new equations. Unknown names are skipped; bad values are not taken.
    public func loadPreferencesFile(_ data: Data, forNewEquations: Bool = true) throws {
        guard data.count < 1 << 20, let file = try? JSONDecoder().decode(PreferencesFile.self, from: data),
              file.format == PreferencesFile.formatName else { throw PreferencesFileError.notAPreferencesFile }
        var st = Self.factoryStyles
        for (k, v) in file.styles { if let s = Style(rawValue: k), !v.family.isEmpty { st[s] = v } }
        var sz = Self.factorySizes
        if let f = file.sizes.full, SizeDefinition.fullRange.contains(f) { sz.fullPoints = f }
        for (k, v) in file.sizes.percent ?? [:] {
            if let r = SizeRole(rawValue: k), SizeDefinition.percentRange.contains(v) { sz.percent[r] = v }
        }
        if let i = file.sizes.increment, SizeDefinition.incrementRange.contains(i) { sz.increment = i }
        var sp = Self.factorySpacing
        for (k, v) in file.spacing { if let d = SpacingDimension(rawValue: k), Equation.spacingRange.contains(v) { sp[d] = v } }
        styles = st
        sizes = sz
        spacing = sp
        commit(forNewEquations ? [.styles, .sizes, .spacing] : [])
    }

    /// Preferences > Functions Recognized (#222): the names the Math style sets in the Function
    /// style, longest first. Kept in user defaults; Reset gives `AutoStyle.functionNames`.
    public private(set) var functionNames = AutoStyle.functionNames

    public func setFunctionNames(_ names: [String]) {
        functionNames = AutoStyle.sortedFunctions(names.filter(AutoStyle.isValidFunctionName))
        if functionNames == AutoStyle.functionNames {
            defaults.removeObject(forKey: Self.functionsKey)
        } else {
            defaults.set(functionNames, forKey: Self.functionsKey)
        }
        onChange?()
    }

    /// Fence Alignment for new fence templates (Format > Fence Alignment…, #219).
    public private(set) var fenceDefaults = FenceDefaults()

    public func setFenceDefaults(_ new: FenceDefaults) {
        fenceDefaults = new
        defaults.set(try? JSONEncoder().encode(new), forKey: Self.fenceDefaultsKey)
    }

    /// Sets the zoom (clamped to `zoomRange`) and keeps it in user defaults.
    public func setZoom(_ new: CGFloat) {
        zoom = min(max(new, Self.zoomRange.lowerBound), Self.zoomRange.upperBound)
        defaults.set(Double(zoom), forKey: Self.zoomKey)
    }

    // MARK: Tables

    /// `forNewEquations` false: the change is for the current equation only, not saved
    /// (the Define dialogs' "Use for new equations" box).
    public func setStyles(_ new: [Style: StyleFont], forNewEquations: Bool = true) {
        styles = Self.factoryStyles.merging(new) { $1 }
        commit(forNewEquations ? [.styles] : [])
    }

    public func setSizes(_ new: SizeTable, forNewEquations: Bool = true) {
        sizes = new
        commit(forNewEquations ? [.sizes] : [])
    }

    public func setSpacing(_ new: [SpacingDimension: Double], forNewEquations: Bool = true) {
        spacing = Self.factorySpacing.merging(new) { $1 }
        commit(forNewEquations ? [.spacing] : [])
    }

    enum Table { case styles, sizes, spacing }

    private func commit(_ tables: Set<Table>) {
        if tables.isEmpty { onChange?() } else { save(tables) }
    }

    /// The layout engine for these tables.
    public var layout: LinearLayout {
        LinearLayout(fonts: fontTable, sizes: sizes, spacing: layoutSpacing, functionNames: functionNames)
    }

    /// FontTable for the styles. Factory entries keep the standard PostScript names.
    public var fontTable: FontTable {
        var table = FontTable.standard
        for (style, font) in styles where font != Self.factoryStyles[style] {
            table.specs[style] = Self.spec(for: font)
        }
        return table
    }

    /// Define Spacing row -> the layout `Spacing` field it sets. Every row the layout
    /// has a field for (#88); the other rows are kept in the settings only.
    static let layoutFields: [(SpacingDimension, WritableKeyPath<Spacing, Double>)] = [
        (.lineSpacing, \.lineSpacing),
        (.matrixRowSpacing, \.matrixRowSpacing),
        (.matrixColumnSpacing, \.matrixColumnSpacing),
        (.fractionBarOverhang, \.fractionBarOverhang),
        (.fenceOverhang, \.fenceOverhang),
        (.minimumGap, \.minimumGap),
        (.radicalGapHorizontal, \.radicalHorizontalGap),
        (.embellishmentGap, \.embellishmentGap),
        (.boxStrokeThickness, \.boxStrokeThickness),
        (.strikeThroughThickness, \.strikeThickness),
        (.matrixLineThickness, \.matrixLineThickness),
    ]

    /// Define Spacing rows that scale MATH table constants or a layout value tuned on its own:
    /// the layout value times (row value / factory value), so factory values keep the layout (#157).
    static let scaleFields: [(SpacingDimension, Spacing.Scale)] = [
        (.superscriptHeight, .superscriptHeight), (.subscriptDepth, .subscriptDepth), (.subSupGap, .subSupGap),
        (.limitHeight, .limitHeight), (.limitDepth, .limitDepth), (.numeratorHeight, .numeratorHeight),
        (.denominatorDepth, .denominatorDepth), (.fractionBarThickness, .fractionBarThickness),
        (.subfractionBarThickness, .subfractionBarThickness), (.fractionGap, .fractionGap),
        (.operatorSpacing, .operatorSpacing), (.nonOperatorSpacing, .nonOperatorSpacing),
        (.radicalGapVertical, .radicalGapVertical), (.radicalStrokeThickness, .radicalStrokeThickness),
    ]

    /// Rows with no layout meaning here (shown, kept, and marked in the dialog):
    /// - Limit line spacing: a limit is one line; a pile in a limit uses Line spacing.
    /// - Radical width: the radical sign is the STIX Two Math glyph at its own width.
    public static let unusedDimensions: Set<SpacingDimension> = [.limitLineSpacing, .radicalWidth]

    /// Spacing for the layout: the Define Spacing dimensions that the layout uses.
    public var layoutSpacing: Spacing {
        var s = Spacing.standard
        for (dim, field) in Self.layoutFields {
            if let v = spacing[dim] { s[keyPath: field] = v }
        }
        for (dim, scale) in Self.scaleFields {
            if let v = spacing[dim], v != dim.factoryValue { s.scales[scale] = v / dim.factoryValue }
        }
        if let v = spacing[.horizontalFenceGap] {
            s.fenceGap = Spacing.standard.fenceGap * v / SpacingDimension.horizontalFenceGap.factoryValue
        }
        if let v = spacing[.characterWidth] { s.characterWidth = v }
        if let v = spacing[.primeHeight] { s.primeRaise = v - SpacingDimension.primeHeight.factoryValue }
        return s
    }

    /// PostScript name for a family and face; a family with no italic face is slanted.
    public static func spec(for font: StyleFont) -> FontTable.Spec {
        var traits: NSFontTraitMask = []
        if font.bold { traits.insert(.boldFontMask) }
        if font.italic { traits.insert(.italicFontMask) }
        let fm = NSFontManager.shared
        if let f = fm.font(withFamily: font.family, traits: traits, weight: 5, size: 12) {
            let got = fm.traits(of: f)
            let slant = font.italic && !got.contains(.italicFontMask)
            return FontTable.Spec(f.fontName, slanted: slant)
        }
        if let f = fm.font(withFamily: font.family, traits: [], weight: 5, size: 12) {
            return FontTable.Spec(f.fontName, slanted: font.italic)
        }
        return FontTable.Spec("Times-Roman", slanted: font.italic)
    }

    // MARK: User defaults

    struct Stored: Codable {
        var styles: [String: StyleFont]?
        var full: Double?
        var percent: [String: Double]?
        var increment: Double?
        var spacing: [String: Double]?
    }

    private func load() {
        if let data = defaults.data(forKey: Self.stylesKey),
           let d = try? JSONDecoder().decode([String: StyleFont].self, from: data) {
            for (k, v) in d { if let s = Style(rawValue: k) { styles[s] = v } }
        }
        if let data = defaults.data(forKey: Self.sizesKey), let d = try? JSONDecoder().decode(Stored.self, from: data) {
            if let f = d.full { sizes.fullPoints = f }
            for (k, v) in d.percent ?? [:] { if let r = SizeRole(rawValue: k) { sizes.percent[r] = v } }
            if let i = d.increment { sizes.increment = i }
        }
        if let data = defaults.data(forKey: Self.spacingKey),
           let d = try? JSONDecoder().decode([String: Double].self, from: data) {
            for (k, v) in d { if let s = SpacingDimension(rawValue: k) { spacing[s] = v } }
        }
        if let z = defaults.object(forKey: Self.zoomKey) as? Double, z.isFinite, Self.zoomRange.contains(CGFloat(z)) {
            zoom = CGFloat(z)
        }
        if let tab = defaults.object(forKey: Self.selectedTabKey) as? Int, tab >= 0 { selectedTab = tab }
        if let names = defaults.stringArray(forKey: Self.functionsKey) {
            functionNames = AutoStyle.sortedFunctions(names.filter(AutoStyle.isValidFunctionName))
        }
        if let data = defaults.data(forKey: Self.fenceDefaultsKey), let f = try? JSONDecoder().decode(FenceDefaults.self, from: data) {
            fenceDefaults = f
        }
        if let data = defaults.data(forKey: Self.workspaceKey), let w = try? JSONDecoder().decode(Workspace.self, from: data) {
            workspace = w
        }
    }

    private func save(_ tables: Set<Table>) {
        let enc = JSONEncoder()
        enc.outputFormatting = .sortedKeys
        if tables.contains(.styles) {
            let st = Dictionary(uniqueKeysWithValues: styles.map { ($0.key.rawValue, $0.value) })
            defaults.set(try? enc.encode(st), forKey: Self.stylesKey)
        }
        if tables.contains(.sizes) {
            let sz = Stored(full: sizes.fullPoints,
                            percent: Dictionary(uniqueKeysWithValues: sizes.percent.map { ($0.key.rawValue, $0.value) }),
                            increment: sizes.increment)
            defaults.set(try? enc.encode(sz), forKey: Self.sizesKey)
        }
        if tables.contains(.spacing) {
            let sp = Dictionary(uniqueKeysWithValues: spacing.map { ($0.key.rawValue, $0.value) })
            defaults.set(try? enc.encode(sp), forKey: Self.spacingKey)
        }
        onChange?()
    }
}
