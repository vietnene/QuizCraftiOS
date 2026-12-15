import Foundation

/// Auto-detects and converts legacy Vietnamese TCVN3 (ABC / .VnTime) encoded text to clean Unicode.
enum TCVN3Converter {
    private static let map: [Unicode.Scalar: Character] = [
        // Lowercase a / ă / â
        "\u{00B5}": "à", "\u{00B8}": "á", "\u{00B6}": "ả", "\u{00B7}": "ã", "\u{00B9}": "ạ",
        "\u{00A8}": "ă", "\u{00BB}": "ằ", "\u{00BE}": "ắ", "\u{00BC}": "ẳ", "\u{00BD}": "ẵ", "\u{00C6}": "ặ",
        "\u{00A9}": "â", "\u{00C7}": "ầ", "\u{00CA}": "ấ", "\u{00C8}": "ẩ", "\u{00C9}": "ẫ", "\u{00CB}": "ậ",
        // đ / Đ
        "\u{00AE}": "đ", "\u{00A7}": "Đ",
        // e / ê
        "\u{00CC}": "è", "\u{00D0}": "é", "\u{00CE}": "ẻ", "\u{00CF}": "ẽ", "\u{00D1}": "ẹ",
        "\u{00AA}": "ê", "\u{00D2}": "ề", "\u{00D5}": "ế", "\u{00D3}": "ể", "\u{00D4}": "ễ", "\u{00D6}": "ệ",
        // i
        "\u{00D7}": "ì", "\u{00DD}": "í", "\u{00D8}": "ỉ", "\u{00DC}": "ĩ", "\u{00DE}": "ị",
        // o / ô / ơ
        "\u{00DF}": "ò", "\u{00E3}": "ó", "\u{00E1}": "ỏ", "\u{00E2}": "õ", "\u{00E4}": "ọ",
        "\u{00AB}": "ô", "\u{00E5}": "ồ", "\u{00E8}": "ố", "\u{00E6}": "ổ", "\u{00E7}": "ỗ", "\u{00E9}": "ộ",
        "\u{00AC}": "ơ", "\u{00EA}": "ờ", "\u{00ED}": "ớ", "\u{00EB}": "ở", "\u{00EC}": "ỡ", "\u{00EE}": "ợ",
        // u / ư
        "\u{00EF}": "ù", "\u{00F3}": "ú", "\u{00F1}": "ủ", "\u{00F2}": "ũ", "\u{00F4}": "ụ",
        "\u{00AD}": "ư", "\u{00F5}": "ừ", "\u{00F8}": "ứ", "\u{00F6}": "ử", "\u{00F7}": "ữ", "\u{00F9}": "ự",
        // y
        "\u{00FA}": "ỳ", "\u{00FD}": "ý", "\u{00FB}": "ỷ", "\u{00FC}": "ỹ", "\u{00FE}": "ỵ",
        // Uppercase TCVN3
        "\u{00A1}": "Ă", "\u{00A2}": "Â", "\u{00A3}": "Ê", "\u{00A4}": "Ô", "\u{00A5}": "Ơ", "\u{00A6}": "Ư"
    ]

    // Distinctive TCVN3 markers that rarely/never appear inside normal Unicode Vietnamese text
    private static let strongIndicators: Set<Unicode.Scalar> = [
        "\u{00B5}", "\u{00B6}", "\u{00B7}", "\u{00B8}", "\u{00B9}",
        "\u{00A8}", "\u{00A9}", "\u{00AA}", "\u{00AB}", "\u{00AC}", "\u{00AE}", "\u{00A7}",
        "\u{00BB}", "\u{00BC}", "\u{00BD}", "\u{00BE}", "\u{00C6}", "\u{00C7}", "\u{00C8}",
        "\u{00C9}", "\u{00CA}", "\u{00CB}", "\u{00CC}", "\u{00CE}", "\u{00CF}", "\u{00D0}",
        "\u{00D1}", "\u{00D2}", "\u{00D3}", "\u{00D4}", "\u{00D5}", "\u{00D6}", "\u{00D7}",
        "\u{00D8}", "\u{00DC}", "\u{00DD}", "\u{00DE}", "\u{00DF}", "\u{00E5}", "\u{00E6}",
        "\u{00E7}", "\u{00EE}", "\u{00EF}", "\u{00F1}", "\u{00F5}", "\u{00F6}", "\u{00F7}",
        "\u{00F8}", "\u{00FB}", "\u{00FC}", "\u{00FE}"
    ]

    static func looksLikeTCVN3(_ text: String) -> Bool {
        var unicodeVietnameseCount = 0
        var indicatorCount = 0

        for scalar in text.unicodeScalars {
            let v = scalar.value
            // Vietnamese Extended Additional range (ạ ả ấ ầ ... ỵ) + ă đ ơ ư
            if (v >= 0x1EA0 && v <= 0x1EF9) || v == 0x0102 || v == 0x0103 || v == 0x0110 || v == 0x0111 || v == 0x01A0 || v == 0x01A1 || v == 0x01AF || v == 0x01B0 {
                unicodeVietnameseCount += 1
            } else if strongIndicators.contains(scalar) {
                indicatorCount += 1
            }
        }

        // If already has significant genuine Unicode Vietnamese, do not convert unless indicator dominates
        if unicodeVietnameseCount >= 2 && indicatorCount <= unicodeVietnameseCount {
            return false
        }
        return indicatorCount >= 2 || (indicatorCount == 1 && unicodeVietnameseCount == 0 && containsTCVN3WordPattern(text))
    }

    private static func containsTCVN3WordPattern(_ text: String) -> Bool {
        // Common short TCVN3 syllables like "lµ", "m·", "râ", "b¶n", "cña", "®ã", "nµo"
        let patterns = ["l\u{00B5}", "m\u{00B7}", "b\u{00B6}", "c\u{00F1}", "\u{00AE}\u{00E3}", "n\u{00B5}", "v\u{00B5}", "t\u{00F5}", "®­", "®-"]
        return patterns.contains { text.contains($0) }
    }

    static func convertIfNeeded(_ text: String) -> (String, Bool) {
        guard looksLikeTCVN3(text) else {
            return (text, false)
        }
        var pre = text
        // Fix common PDF hyphenation where TCVN3 U+00AD ("ư") was exported as ASCII "-"
        pre = pre.replacingOccurrences(of: "\u{00AE}-\u{00EE}c", with: "\u{00AE}\u{00AD}\u{00EE}c") // được
        pre = pre.replacingOccurrences(of: "ng-\u{00EA}i", with: "ng\u{00AD}\u{00EA}i")          // người
        pre = pre.replacingOccurrences(of: "ch-\u{00AC}ng", with: "ch\u{00AD}\u{00AC}ng")        // chương
        pre = pre.replacingOccurrences(of: "tr-\u{00AC}\u{00EA}ng", with: "tr\u{00AD}\u{00EA}ng") // trường
        pre = pre.replacingOccurrences(of: "\u{00AE}-\u{00EA}ng", with: "\u{00AE}\u{00AD}\u{00EA}ng") // đường
        pre = pre.replacingOccurrences(of: "th-\u{00AC}\u{00EA}ng", with: "th\u{00AD}\u{00EA}ng") // thường
        pre = pre.replacingOccurrences(of: "th- \u{00AE}i\u{00D6}n", with: "th\u{00AD} \u{00AE}i\u{00D6}n") // thư điện
        pre = pre.replacingOccurrences(of: "nh\u{00AD}\u{00AC}", with: "nh\u{00AD}")             // như typo

        var result = ""
        result.reserveCapacity(pre.count)
        for scalar in pre.unicodeScalars {
            if let mapped = map[scalar] {
                result.append(mapped)
            } else {
                result.unicodeScalars.append(scalar)
            }
        }
        return (result, true)
    }
}
