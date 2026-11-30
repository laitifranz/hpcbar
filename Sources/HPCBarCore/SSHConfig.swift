import Foundation

/// Reads the host aliases of an OpenSSH client configuration, to offer them where an SSH host
/// is asked for. Only files on this Mac are read; nothing is connected to.
public enum SSHConfig {
    /// The aliases named by the `Host` lines of `text`, in order, each once.
    ///
    /// Patterns (`*`, `?`, `!`) are left out: they are not hosts to connect to. So is anything
    /// `SSH.isValidHost` would refuse, since it could not be saved.
    public static func hosts(in text: String) -> [String] {
        hosts(at: "", home: "", read: { _ in text }, expand: { _ in [] })
    }

    /// The aliases of the configuration at `path` and of every file it includes, in the order
    /// `ssh` reads them, each once.
    ///
    /// - Parameters:
    ///   - home: the user's home folder; an included path starting with `~/` is under it, and a
    ///     relative one is under its `.ssh`.
    ///   - read: the text of a file, or nil when it cannot be read.
    ///   - expand: the existing files a path with wildcards stands for.
    public static func hosts(
        at path: String, home: String, read: (String) -> String?, expand: (String) -> [String]
    ) -> [String] {
        var found: [String] = []
        var visited: Set<String> = []
        collect(path, home: home, depth: 0, read: read, expand: expand, visited: &visited, into: &found)
        return found
    }

    /// The aliases of the user's own configuration, `~/.ssh/config`. Reads files: call it off
    /// the main thread.
    public static func userHosts(home: URL = .homeDirectory) -> [String] {
        let home = home.path(percentEncoded: false).trimmingSuffix("/")
        return hosts(
            at: "\(home)/.ssh/config", home: home,
            read: { try? String(contentsOfFile: $0, encoding: .utf8) },
            expand: glob
        )
    }

    // MARK: - Reading

    /// `ssh` gives up on includes nested deeper than this.
    private static let maxDepth = 16

    private static func collect(
        _ path: String, home: String, depth: Int, read: (String) -> String?, expand: (String) -> [String],
        visited: inout Set<String>, into found: inout [String]
    ) {
        guard depth <= maxDepth, visited.insert(path).inserted, let text = read(path) else { return }
        // A file is read where it is included, so its hosts come before those after the line.
        for (keyword, arguments) in directives(in: text) {
            if keyword == "host" {
                for alias in arguments where isAlias(alias) && !found.contains(alias) { found.append(alias) }
            } else if keyword == "include" {
                for argument in arguments {
                    for file in expand(resolve(argument, home: home)) {
                        collect(
                            file, home: home, depth: depth + 1, read: read, expand: expand, visited: &visited,
                            into: &found)
                    }
                }
            }
        }
    }

    /// Where `ssh` looks for an included path.
    private static func resolve(_ path: String, home: String) -> String {
        if path == "~" { return home }
        if path.hasPrefix("~/") { return home + path.dropFirst(1) }
        if path.hasPrefix("/") { return path }
        return "\(home)/.ssh/\(path)"
    }

    private static func isAlias(_ word: String) -> Bool {
        !word.contains(where: { "*?!".contains($0) }) && SSH.isValidHost(word)
    }

    /// Each line of `text` that sets something: its keyword in lower case and its arguments.
    private static func directives(in text: String) -> [(keyword: String, arguments: [String])] {
        text.split(whereSeparator: \.isNewline).compactMap { line in
            let words = words(of: line)
            guard let keyword = words.first else { return nil }
            return (keyword.lowercased(), Array(words.dropFirst()))
        }
    }

    /// Splits a line as `ssh` does: at blanks, at the `=` after the keyword, keeping what is in
    /// double quotes together, and stopping at a comment.
    private static func words(of line: Substring) -> [String] {
        var words: [String] = []
        var word = ""
        var quoted = false
        var started = false
        // Only the first `=`, between the keyword and its arguments, separates.
        var sawEquals = false
        func end() {
            if started { words.append(word) }
            word = ""
            started = false
        }
        for character in line {
            if character == "\"" {
                quoted.toggle()
                started = true
            } else if quoted {
                word.append(character)
            } else if character == "#", !started {
                break
            } else if character == "=", !sawEquals, words.count + (started ? 1 : 0) == 1 {
                sawEquals = true
                end()
            } else if character.isWhitespace {
                end()
            } else {
                word.append(character)
                started = true
            }
        }
        end()
        return words
    }

    private static func glob(_ pattern: String) -> [String] {
        var result = glob_t()
        defer { globfree(&result) }
        guard Darwin.glob(pattern, 0, nil, &result) == 0, let paths = result.gl_pathv else { return [] }
        return (0..<Int(result.gl_pathc)).compactMap { paths[$0].map { String(cString: $0) } }
    }
}

extension String {
    fileprivate func trimmingSuffix(_ suffix: String) -> String {
        hasSuffix(suffix) && count > suffix.count ? String(dropLast(suffix.count)) : self
    }
}
