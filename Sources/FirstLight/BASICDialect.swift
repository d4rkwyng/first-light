import Foundation

/// Which BASIC a typed listing was written for. The two differ: Integer BASIC
/// divides without decimals, RND(6) gives 0 to 5 and A$(2,4) cuts text;
/// Microsoft BASIC has decimals, RND(1) below 1 and MID$.
enum BASICDialect {
    case integer
    case microsoft

    /// Nil when nothing in the listing settles it, or both seem to apply.
    init?(of listing: String) {
        // text in quotes and remarks says nothing about the language
        let code = listing.uppercased()
            .replacingOccurrences(of: "[\u{201C}\u{201D}]", with: "\"", options: .regularExpression)
            .split(whereSeparator: \.isNewline)
            .map { line in
                line.replacingOccurrences(of: "\"[^\"]*(\"|$)", with: "\"\"", options: .regularExpression)
                    .replacingOccurrences(of: #"\bREM\b.*"#, with: "", options: .regularExpression)
            }
            .joined(separator: "\n")
        func has(_ patterns: [String]) -> Bool {
            patterns.contains { code.range(of: $0, options: .regularExpression) != nil }
        }
        let integer = has(Self.integerOnly), microsoft = has(Self.microsoftOnly)
        guard integer != microsoft else { return nil }
        self = integer ? .integer : .microsoft
    }

    private static let integerOnly = [
        "#",                                       // not equal
        #"\b(LOMEM|HIMEM)\b"#,
        #"\bMOD\b"#,
        #"\bCALL\b"#,
        #"(?m)(^\s*\d+|:|\bTHEN)\s*TAB\b"#,        // TAB as a statement
        #"\bRND\s*\(\s*([2-9]|[1-9]\d+)\s*\)"#,    // a whole number below that
        #"\bINPUT\s*""\s*,"#,                      // a comma after the question
        #"(?<![A-Z])[A-Z]\d?\$\s*\([^()]*,"#,      // A$(2,4)
    ]

    private static let microsoftOnly = [
        #"\b(LEFT|RIGHT|MID|CHR|STR)\$"#,
        #"\b(INT|SQR|SIN|COS|TAN|ATN|LOG|EXP|VAL|FRE)\s*\("#,
        #"\b(DATA|READ|RESTORE)\b"#,
        #"\bON\b[^:\n]*\bGO\s*(TO|SUB)\b"#,
        #"\bDEF\s*FN"#,
        #"\bGET\b"#,
        #"\d*\.\d"#,                               // decimals
        #"\bRND\s*\(\s*[01]\s*\)"#,
        #"(?m)\bNEXT\s*($|:)"#,                    // no variable named
        #"\bINPUT\s*""\s*;"#,
    ]
}
