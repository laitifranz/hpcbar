// Checks the translations in Resources/Localization against the code and against each other.
// Run from the repo root: swift Scripts/check_strings.swift
//
// The English text in the code is the key of each translation, so a string reworded in the code
// silently loses its translations. This builds the package with the compiler writing out every
// localizable string it finds, and fails when:
// - the code has a string that en.lproj/Localizable.strings lacks, or the other way round;
// - a language lacks a key of the English file, or has one the English file lacks;
// - a translation does not have the placeholders (%@, %lld, {token}) of its key.
import Foundation

/// Strings the code passes to SwiftUI as text that are not language: names and placeholders.
let notLanguage: Set<String> = ["HPCBar", "JUWELS", "https://…", "%@ · %@ · %@"]
let folder = URL(fileURLWithPath: "Resources/Localization")
let files = FileManager.default
var problems: [String] = []

func run(_ arguments: [String]) -> Int32 {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
    process.arguments = arguments
    process.standardOutput = FileHandle.standardError
    try? process.run()
    process.waitUntilExit()
    return process.terminationStatus
}

func table(_ name: String, of language: String) -> [String: String] {
    let url = folder.appendingPathComponent("\(language).lproj/\(name).strings")
    guard let data = try? Data(contentsOf: url),
        let list = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: String]
    else {
        problems.append("\(url.path) is missing or is not a valid strings file")
        return [:]
    }
    return list
}

/// The placeholders of `text` in the order of its arguments: "%2$@ of %1$lld" gives ["lld", "@"].
/// Tokens in braces follow, sorted: they are replaced by name, not by position.
func placeholders(of text: String) -> [String] {
    var numbered: [Int: String] = [:]
    var next = 1
    for match in text.matches(of: #/%(?:(\d+)\$)?(@|lld|d)/#) {
        let position = match.1.flatMap { Int($0) } ?? next
        numbered[position] = String(match.2)
        next += 1
    }
    let arguments = numbered.sorted { $0.key < $1.key }.map(\.value)
    return arguments + text.matches(of: #/\{\w+\}/#).map { String($0.output) }.sorted()
}

// What the code says.
let scratch = files.temporaryDirectory.appendingPathComponent("hpcbar-strings-\(UUID().uuidString)")
let extracted = scratch.appendingPathComponent("strings")
try files.createDirectory(at: extracted, withIntermediateDirectories: true)
defer { try? files.removeItem(at: scratch) }
let build = run([
    "swift", "build", "--build-path", scratch.appendingPathComponent("build").path,
    "-Xswiftc", "-emit-localized-strings", "-Xswiftc", "-emit-localized-strings-path", "-Xswiftc", extracted.path,
])
guard build == 0 else { fatalError("swift build failed") }

struct Extraction: Decodable {
    struct Entry: Decodable { let key: String }
    let tables: [String: [Entry]]
}
var inCode: Set<String> = []
for url in try files.contentsOfDirectory(at: extracted, includingPropertiesForKeys: nil)
where url.pathExtension == "stringsdata" {
    let extraction = try JSONDecoder().decode(Extraction.self, from: Data(contentsOf: url))
    inCode.formUnion(extraction.tables["Localizable"]?.map(\.key) ?? [])
}
inCode.subtract(notLanguage)

// What the English file says.
let english = table("Localizable", of: "en")
let countries = table("Countries", of: "en")
for key in inCode.subtracting(english.keys).sorted() {
    problems.append("en: missing \"\(key)\", which the code uses")
}
for key in Set(english.keys).subtracting(inCode).sorted() {
    problems.append("en: \"\(key)\" is not used by the code")
}

// What every other language says.
let languages = try files.contentsOfDirectory(atPath: folder.path)
    .filter { $0.hasSuffix(".lproj") }.map { String($0.dropLast(6)) }.sorted()
for language in languages {
    for (name, reference) in [("Localizable", english), ("Countries", countries)] {
        let translated = table(name, of: language)
        for key in Set(reference.keys).subtracting(translated.keys).sorted() {
            problems.append("\(language): \(name) lacks \"\(key)\"")
        }
        for key in Set(translated.keys).subtracting(reference.keys).sorted() {
            problems.append("\(language): \(name) has \"\(key)\", which English does not")
        }
        for (key, value) in translated.sorted(by: { $0.key < $1.key })
        where placeholders(of: key) != placeholders(of: value) {
            problems.append("\(language): the placeholders of \"\(value)\" differ from those of \"\(key)\"")
        }
        if translated.values.contains(where: \.isEmpty) { problems.append("\(language): \(name) has an empty value") }
    }
}

guard problems.isEmpty else {
    print(problems.joined(separator: "\n"))
    print("\(problems.count) problems")
    exit(1)
}
print("\(english.count) strings in \(languages.joined(separator: ", ")): all in step with the code")
