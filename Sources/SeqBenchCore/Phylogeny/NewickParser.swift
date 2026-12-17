import Foundation

public enum NewickParseError: LocalizedError {
    case emptyInput
    case unexpectedCharacter(Character, Int)
    case unexpectedEndOfInput
    case invalidBranchLength(String)

    public var errorDescription: String? {
        switch self {
        case .emptyInput:
            return "Newick string is empty."
        case .unexpectedCharacter(let ch, let pos):
            return "Unexpected character '\(ch)' at position \(pos) in Newick string."
        case .unexpectedEndOfInput:
            return "Unexpected end of Newick string."
        case .invalidBranchLength(let token):
            return "Invalid branch length value '\(token)' in Newick string."
        }
    }
}

/// 递归下降 Newick 格式解析器（支持引号标签、科学计数法分支长度与节点支持率）
public enum NewickParser {
    public static func parse(_ raw: String) throws -> PhyloNode {
        let trimmed = FastaParser.stripBOM(raw).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw NewickParseError.emptyInput
        }
        var cursor = Cursor(chars: Array(trimmed))
        let root = try parseSubtree(&cursor)
        cursor.skipWhitespace()
        if cursor.peek() == ";" {
            cursor.advance()
        }
        return root
    }

    private struct Cursor {
        let chars: [Character]
        var index: Int = 0

        var isAtEnd: Bool { index >= chars.count }

        func peek() -> Character? {
            guard index < chars.count else { return nil }
            return chars[index]
        }

        mutating func advance() {
            index += 1
        }

        mutating func skipWhitespace() {
            while let ch = peek(), ch.isWhitespace {
                advance()
            }
        }
    }

    private static func parseSubtree(_ cursor: inout Cursor) throws -> PhyloNode {
        cursor.skipWhitespace()
        var children: [PhyloNode] = []

        if cursor.peek() == "(" {
            cursor.advance()
            while true {
                let child = try parseSubtree(&cursor)
                children.append(child)
                cursor.skipWhitespace()
                guard let next = cursor.peek() else {
                    throw NewickParseError.unexpectedEndOfInput
                }
                if next == "," {
                    cursor.advance()
                } else if next == ")" {
                    cursor.advance()
                    break
                } else {
                    throw NewickParseError.unexpectedCharacter(next, cursor.index)
                }
            }
        }

        cursor.skipWhitespace()
        let label = parseLabel(&cursor)

        cursor.skipWhitespace()
        var branchLength: Double?
        if cursor.peek() == ":" {
            cursor.advance()
            cursor.skipWhitespace()
            let lenStr = parseToken(&cursor)
            guard let val = Double(lenStr) else {
                throw NewickParseError.invalidBranchLength(lenStr)
            }
            branchLength = max(0.0, val)
        }

        // 内部节点的数值标签解析为支持率（兼容 FastTree 0.952 及 IQ-TREE 95.2/99）
        var name = label
        var support: Double?
        if !children.isEmpty && !label.isEmpty {
            if let direct = Double(label) {
                support = direct
                name = ""
            } else if label.contains("/") {
                let parts = label.split(separator: "/")
                if let last = parts.last, let val = Double(last) {
                    support = val
                    name = ""
                } else if let first = parts.first, let val = Double(first) {
                    support = val
                    name = ""
                }
            }
        }

        return PhyloNode(
            name: name,
            branchLength: branchLength,
            support: support,
            children: children
        )
    }

    private static func parseLabel(_ cursor: inout Cursor) -> String {
        cursor.skipWhitespace()
        guard let first = cursor.peek() else { return "" }
        if first == "'" || first == "\"" {
            let quote = first
            cursor.advance()
            var out = String()
            while let ch = cursor.peek() {
                cursor.advance()
                if ch == quote {
                    // 连续两个引号视为转义引号
                    if cursor.peek() == quote {
                        out.append(quote)
                        cursor.advance()
                    } else {
                        break
                    }
                } else {
                    out.append(ch)
                }
            }
            return out
        }
        return parseToken(&cursor)
    }

    private static func parseToken(_ cursor: inout Cursor) -> String {
        var out = String()
        while let ch = cursor.peek() {
            if ch == "," || ch == ")" || ch == "(" || ch == ":" || ch == ";" {
                break
            }
            out.append(ch)
            cursor.advance()
        }
        return out.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// Newick 格式序列化器
public enum NewickSerializer {
    public static func serialize(_ root: PhyloNode) -> String {
        serializeNode(root, isRoot: true) + ";"
    }

    private static func serializeNode(_ node: PhyloNode, isRoot: Bool) -> String {
        var result = ""
        if !node.children.isEmpty {
            let inner = node.children.map { serializeNode($0, isRoot: false) }.joined(separator: ",")
            result += "(\(inner))"
            if let support = node.support {
                if support <= 1.0 && support > 0.0 {
                    result += String(format: "%.3f", support)
                } else {
                    result += String(format: "%.1f", support)
                }
            } else if !node.name.isEmpty {
                result += formatLabel(node.name)
            }
        } else {
            result += formatLabel(node.name)
        }

        if !isRoot, let length = node.branchLength {
            result += ":" + String(format: "%.6f", max(0.0, length))
        }
        return result
    }

    private static func formatLabel(_ label: String) -> String {
        let specialChars = CharacterSet(charactersIn: " \t\n\r():;,[]'")
        if label.rangeOfCharacter(from: specialChars) != nil {
            let escaped = label.replacingOccurrences(of: "'", with: "''")
            return "'\(escaped)'"
        }
        return label
    }
}
