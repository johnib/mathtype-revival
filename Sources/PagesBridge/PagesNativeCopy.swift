// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import AppKit
import CryptoKit
import Diagnostics
import MathExport

/// An equation in the format in which Pages copies its own text (#682).
///
/// Pages takes a picture from RTFD in 0.15 s and its own format in 0.05 s (measured), and only this one has the Baseline
/// Shift. So one paste puts the equation at its height, with no step in the menus, no selection and one Undo.
///
/// The format is private to Pages. A copy with a missing part crashed Pages, so nothing here is built from parts: it is
/// a copy that Pages 16.0 made of the picture and its U+200B, with only the shift, the size, the hash and the PDF
/// changed, all of the same length. Another version of Pages gets RTFD, until this is tested with it. Pages puts in
/// nothing when it does not take the data, and Edit > Undo shows that.
///
/// How it was made and what each part is: docs/architecture.md, "The format of Pages".
enum PagesNativeCopy {
    /// The versions of Pages that this was tested with.
    static func isTested(_ version: AppVersion?) -> Bool { version?.major == 16 && version?.minor == 0 }

    private static let prefix = "com.apple.iWork."
    /// The PDF of the equation in the copy.
    static let pdfType = NSPasteboard.PasteboardType(prefix + "TSPData.24")
    /// What the copy has, for the menus of Pages. Without them Pages pastes nothing (measured).
    private static let states = [
        "hasNativeTypes", "hasNativeText", "hasNativeDrawables", "hasTextStoragesAttachmentsAllowed", "applicationName-Pages",
        "numberOfDrawables-1", "countOfObject-1", "elementKinds-1", "attachedElementKinds-1", "maxattachedinlinenestingdepth-1",
    ]

    /// nil: not a copy that Pages can take.
    static func content(for pdf: EquationPDF) -> [(type: NSPasteboard.PasteboardType, data: Data)]? {
        let (w, h) = (Float(pdf.size.width), Float(pdf.size.height))
        guard w > 0, h > 0, w.isFinite, h.isFinite, pdf.descent.isFinite,
              var text = Data(base64Encoded: textCopy, options: .ignoreUnknownCharacters),
              var about = Data(base64Encoded: aboutCopy, options: .ignoreUnknownCharacters) else { return nil }
        // 0 - x: the shift of an equation with nothing under the baseline is 0, not -0.
        let done = put(bytes(0 - Float(pdf.descent)), over: bytes(-345.5), times: 1, in: &text)
            && put(bytes(w), over: bytes(1234.5), times: 5, in: &text) && put(bytes(h), over: bytes(2345.5), times: 5, in: &text)
            && put(bytes(w), over: bytes(1234.5), times: 1, in: &about) && put(bytes(h), over: bytes(2345.5), times: 1, in: &about)
            && put(Data(Insecure.SHA1.hash(data: pdf.data)), over: Data(repeating: 0xAA, count: 20), times: 1, in: &about)
        guard done else { return nil }
        func type(_ name: String) -> NSPasteboard.PasteboardType { .init(prefix + name) }
        return [(type("TSPNativeData"), text), (type("TSPNativeMetadata"), about), (pdfType, pdf.data)]
            + states.map { (type("pasteboardState." + $0), Data()) }
    }

    private static func bytes(_ x: Float) -> Data { withUnsafeBytes(of: x.bitPattern.littleEndian) { Data($0) } }

    /// The places are found before the first change: a new value can look like the next mark.
    private static func put(_ new: Data, over old: Data, times: Int, in data: inout Data) -> Bool {
        var places: [Range<Data.Index>] = []
        while let r = data.range(of: old, in: (places.last?.upperBound ?? data.startIndex)..<data.endIndex) { places.append(r) }
        guard places.count == times, new.count == old.count else { return false }
        for r in places { data.replaceSubrange(r, with: new) }
        return true
    }

    // The marks in the two copies: shift -345.5, width 1234.5, height 2345.5, and a hash of twenty 0xAA.
    private static let textCopy = """
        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
        AgAbCKToaRIVCNEPEgMBAAUYPyoJm+hpwNdpmddpCAESBAib6GkqCgoICAASBAjA12kyCAoGCAAQABgAOgoKCAgAEgQImddpcggKBggAEAAYAMIBCAoGCAAQ
        ABgAGwil6GkSFQjRDxIDAQAFGD8qCZvoacDXaZnXaQgBEgQIm+hpKgoKCAgAEgQIwNdpMggKBggAEAAYADoKCggIABIECJnXaXIICgYIABAAGADCAQgKBggA
        EAAYABsIpuhpEhUI0Q8SAwEABRg/Kgmb6GnA12mZ12kIARIECJvoaSoKCggIABIECMDXaTIICgYIABAAGAA6CgoICAASBAiZ12lyCAoGCAAQABgAwgEICgYI
        ABAAGAAbCKfoaRIVCNEPEgMBAAUYPyoJm+hpwNdpmddpCAESBAib6GkqCgoICAASBAjA12kyCAoGCAAQABgAOgoKCAgAEgQImddpcggKBggAEAAYAMIBCAoG
        CAAQABgAGwio6GkSFQjRDxIDAQAFGD8qCZvoacDXaZnXaQgBEgQIm+hpKgoKCAgAEgQIwNdpMggKBggAEAAYADoKCggIABIECJnXaXIICgYIABAAGADCAQgK
        BggAEAAYACQIoOhpEh4In08SAwEABRgkKhKp6Gmq6Gmr6Gms6Gmt6Gmu6GkKBAip6GkKBAiq6GkKBAir6GkSBAis6GkSBAit6GkSBAiu6GkbCKnoaRIVCNEP
        EgMBAAUYPyoJm+hpwNdpmddpCAESBAib6GkqCgoICAASBAjA12kyCAoGCAAQABgAOgoKCAgAEgQImddpcggKBggAEAAYAMIBCAoGCAAQABgAGwiq6GkSFQjR
        DxIDAQAFGD8qCZvoacDXaZnXaQgBEgQIm+hpKgoKCAgAEgQIwNdpMggKBggAEAAYADoKCggIABIECJnXaXIICgYIABAAGADCAQgKBggAEAAYABsIq+hpEhUI
        0Q8SAwEABRg/Kgmb6GnA12mZ12kIARIECJvoaSoKCggIABIECMDXaTIICgYIABAAGAA6CgoICAASBAiZ12lyCAoGCAAQABgAwgEICgYIABAAGAAbCKzoaRIV
        CNEPEgMBAAUYPyoJm+hpwNdpmddpCAESBAib6GkqCgoICAASBAjA12kyCAoGCAAQABgAOgoKCAgAEgQImddpcggKBggAEAAYAMIBCAoGCAAQABgAGwit6GkS
        FQjRDxIDAQAFGD8qCZvoacDXaZnXaQgBEgQIm+hpKgoKCAgAEgQIwNdpMggKBggAEAAYADoKCggIABIECJnXaXIICgYIABAAGADCAQgKBggAEAAYABsIruhp
        EhUI0Q8SAwEABRg/Kgmb6GnA12mZ12kIARIECJvoaSoKCggIABIECMDXaTIICgYIABAAGAA6CgoICAASBAiZ12lyCAoGCAAQABgAwgEICgYIABAAGAAkCKHo
        aRIeCJ9PEgMBAAUYJCoSr+hpsOhpsehpsuhps+hptOhpCgQIr+hpCgQIsOhpCgQIsehpEgQIsuhpEgQIs+hpEgQItOhpGwiv6GkSFQjRDxIDAQAFGD8qCZvo
        acDXaZnXaQgBEgQIm+hpKgoKCAgAEgQIwNdpMggKBggAEAAYADoKCggIABIECJnXaXIICgYIABAAGADCAQgKBggAEAAYABsIsOhpEhUI0Q8SAwEABRg/Kgmb
        6GnA12mZ12kIARIECJvoaSoKCggIABIECMDXaTIICgYIABAAGAA6CgoICAASBAiZ12lyCAoGCAAQABgAwgEICgYIABAAGAAbCLHoaRIVCNEPEgMBAAUYPyoJ
        m+hpwNdpmddpCAESBAib6GkqCgoICAASBAjA12kyCAoGCAAQABgAOgoKCAgAEgQImddpcggKBggAEAAYAMIBCAoGCAAQABgAGwiy6GkSFQjRDxIDAQAFGD8q
        CZvoacDXaZnXaQgBEgQIm+hpKgoKCAgAEgQIwNdpMggKBggAEAAYADoKCggIABIECJnXaXIICgYIABAAGADCAQgKBggAEAAYABsIs+hpEhUI0Q8SAwEABRg/
        Kgmb6GnA12mZ12kIARIECJvoaSoKCggIABIECMDXaTIICgYIABAAGAA6CgoICAASBAiZ12lyCAoGCAAQABgAwgEICgYIABAAGAAbCLToaRIVCNEPEgMBAAUY
        PyoJm+hpwNdpmddpCAESBAib6GkqCgoICAASBAjA12kyCAoGCAAQABgAOgoKCAgAEgQImddpcggKBggAEAAYAMIBCAoGCAAQABgAEAii6GkSCgigThIDAQEA
        GAAVCJ7oaRIPCNMPEgMBAAUYFCoDp+RpCgQIp+RpEAAdAAAAACAALQAAAAAwCKfkaRIqCL0XEgMBAAUYyQEiCAoECgIBDBgBIggKBAoCAQ0YASoJluhpl+hp
        6NdpCkkKHwoKDQAAAAAVAAAAABIKDQBQmkQVAJgSRRgDJQAAAAAaEggAEAIYASUAAEBBLQAAAD8wACgAOAFSBAiX6GlaBAiW6GlgAGgAGgQI6NdpIgoNAFCa
        RBUAmBJFOABKCg0AUJpEFQCYEkVaAggYkAEAmgFUCg4IARIKDQAAAAAVAAAAAAoOCAISCg0AUJpEFQAAAAAKDggCEgoNAFCaRBUAmBJFCg4IAhIKDQAAAAAV
        AJgSRQoCCAUKDggBEgoNAAAAABUAAAAAEAiW6GkSCgiZGBIDCgEAGAAQCJfoaRIKCJkYEgMKAQAYABEI6NdpEgsIyBcSAwEABRiwAQoUEhJpbWFnZS0wLWlt
        YWdlU3R5bGVQBFqVAQpWCh0IAR0AAAAAJQAAAAAtAAAAADUAAIA/YAFtAACAPxUAAIA/GAAgAC0AAIBAMicIAhUAAAAAGAAlAAAAACUAAAAAJQAAAAAlAAAA
        ACUAAAAAJQAAAAAVAACAPxo0Ch0IAR0AAAAAJQAAAAAtAAAAADUAAIA/YAFtAACAPxUAgJ1DHQAAoEAgAS0AAIA/MAA4ACIAKwib6GkSJQiRAxIDAQAFGJwC
        KhiZ12m312nA12nT12no12m53Gn/32m64GkKBAiZ12kKBAi312kKBAjA12kKBAjT12kKBAjo12kKBAi53GkKBAj/32kKBAi64GkSHAoUY2hhcmFjdGVyLXN0
        eWxlLW51bGwSBAjT12kSHAoUY29sdW1uLXN0eWxlLWRlZmF1bHQSBAi53GkSGgoSaW1hZ2UtMC1pbWFnZVN0eWxlEgQI6NdpEh0KFXRleHQtMC1saXN0c3R5
        bGUtTm9uZRIECJnXaRIlCh10ZXh0LTIwLXBhcmFncmFwaHN0eWxlLUJvZHkgMRIECLfXaRIuCiZ0ZXh0LTI5LXBhcmFncmFwaHN0eWxlLUhlYWRlciAmIEZv
        b3RlchIECMDXaSAAKgwKBAjT12kSBAi64GkqDAoECLncaRIECP/faQ==
        """
    private static let aboutCopy = """
        Hwg0EhsI/1USAwEABRiJASIJCgMKAQYQARgBKgO16GkKAxsAARIUY29tLmFwcGxlLlBhZ2VzIDE2LjAaSwgYEhSqqqqqqqqqqqqqqqqqqqqqqqqqqhoMZXF1
        YXRpb24ucGRmIgxlcXVhdGlvbi5wZGZSFaIGEgoKDQBQmkQVAJgSRRgAKAA4ACoUCN6WlOGsxMKhRRCZ/Y+XwavV4BUyBAi16Gk6AwIAABAItehpEgoIh1YS
        AwEABRgA
        """
}
