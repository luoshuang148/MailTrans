import Foundation
import Translation
import NaturalLanguage
import os

struct AppleLocalProvider: TranslationProvider {
    let identifier = "apple-local"
    func language(_ text: String) -> String? {
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text)
        return recognizer.dominantLanguage?.rawValue
    }
    private func looksLikeEnglish(_ texts: [String]) -> Bool {
        let sample = texts.joined(separator: "\n").prefix(8000).lowercased()
        guard sample.filter({ $0.isLetter }).count >= 20 else { return true }
        // Language-specific diacritics that English does not use.
        let foreign = sample.filter { "àáâãäåæçèéêëìíîïðñòóôõöøùúûüýþßłńśźżąćęó".contains($0) }
        guard foreign.isEmpty else { return false }
        let stops = [" the ", " you ", " your ", " this ", " and ", " email ", " for ", " with ", " that ", " from ", " have "]
        return stops.filter { sample.contains($0) }.count >= 2
    }
    func translate(_ input: TranslationInput) async throws -> [String] {
        let targetID = input.target ?? "zh-Hans"
        guard input.texts.count <= 1024, input.texts.reduce(0, { $0 + $1.count }) <= 200000,
              input.texts.allSatisfy({ $0.count <= 10000 }) else { throw ProviderFailure.badRequest }
        let major = input.source ?? language(String(input.texts.joined(separator: "\n").prefix(20000))) ?? "en"
        let target = Locale.Language(identifier: targetID)
        var groups: [String: [Int]] = [:]
        var output = input.texts
        for (index, text) in input.texts.enumerated() {
            let detected = language(text)
            if detected?.hasPrefix("zh") == true && targetID.hasPrefix("zh") { continue }
            let source = input.source ?? (text.count >= 50 ? detected : nil) ?? major
            if source.hasPrefix("zh") && targetID.hasPrefix("zh") { continue }
            groups[source, default: []].append(index)
        }
        let availability = LanguageAvailability(preferredStrategy: .lowLatency)
        var installed: [String] = []
        var missing: [String] = []
        var unsupported: [String] = []
        for source in groups.keys.sorted() {
            switch await availability.status(from: Locale.Language(identifier: source), to: target) {
            case .installed: installed.append(source)
            case .supported: missing.append(source)
            case .unsupported: unsupported.append(source)
            @unknown default: unsupported.append(source)
            }
        }
        // Nothing usable in the whole message: keep the hard failure so the host can offer language setup.
        if installed.isEmpty {
            // Dominant-language detection can misfire on HTML fragments and report a pack we do not
            // need. When the text still looks like English and that pack is ready, translate as English
            // instead of blocking the message behind a false model_missing.
            if looksLikeEnglish(input.texts), !groups.keys.contains(where: { $0.hasPrefix("en") }) {
                if case .installed = await availability.status(from: Locale.Language(identifier: "en"), to: target) {
                    groups = ["en": groups.values.flatMap { $0 }.sorted()]
                    installed = ["en"]
                    missing = []
                    unsupported = []
                }
            }
        }
        if installed.isEmpty {
            if let source = missing.first { throw ProviderFailure.missingModel(source, targetID) }
            if let source = unsupported.first { throw ProviderFailure.unsupportedLanguage(source, targetID) }
            return output
        }
        // Translate installed languages; keep other segments as annotated originals instead of failing the message.
        func note(_ source: String, missingModel: Bool) -> String {
            let code = Locale.Language(identifier: source).languageCode?.identifier ?? source
            let name = Locale(identifier: "zh-Hans").localizedString(forLanguageCode: code) ?? source
            return missingModel ? "〔原文保留：需要\(name)→中文语言包〕" : "〔原文保留：暂不支持\(name)→中文〕"
        }
        for source in missing {
            let prefix = note(source, missingModel: true)
            for index in groups[source]! { output[index] = prefix + input.texts[index] }
        }
        for source in unsupported {
            let prefix = note(source, missingModel: false)
            for index in groups[source]! { output[index] = prefix + input.texts[index] }
        }
        for source in installed {
            let session = TranslationSession(installedSource: Locale.Language(identifier: source), target: target, preferredStrategy: .lowLatency)
            let indices = groups[source]!
            // Bounded batches reduce memory and keep stable positional identifiers.
            for start in stride(from: 0, to: indices.count, by: 32) {
                let chunk = Array(indices[start..<min(start + 32, indices.count)])
                let requests = chunk.map { TranslationSession.Request(sourceText: input.texts[$0], clientIdentifier: String($0)) }
                let responses = try await session.translations(from: requests)
                guard responses.count == chunk.count else { throw ProviderFailure.badRequest }
                var seen = Set<Int>()
                for response in responses {
                    guard let id = response.clientIdentifier, let index = Int(id), chunk.contains(index),
                          seen.insert(index).inserted else { throw ProviderFailure.badRequest }
                    output[index] = response.targetText
                }
            }
        }
        return output
    }
}

@main struct TranslationWorker {
    /// Log only error identity (kind/domain/code) and request shape. Never log message text.
    /// Written to a local file because this short-lived tool's os_log entries are not reliably persisted.
    static func logFailure(_ error: Error, texts: Int, chars: Int) {
        let kind: String
        switch error {
        case ProviderFailure.badRequest: kind = "badRequest"
        case ProviderFailure.missingModel: kind = "missingModel"
        case ProviderFailure.unsupportedLanguage: kind = "unsupportedLanguage"
        case ProviderFailure.unavailableProvider: kind = "unavailableProvider"
        case is CancellationError: kind = "cancellation"
        default: kind = String(describing: type(of: error))
        }
        let ns = error as NSError
        let line = "kind=\(kind) domain=\(ns.domain) code=\(ns.code) texts=\(texts) chars=\(chars)"
        Logger(subsystem: "local.codex.mailtranslationprobe", category: "translation")
            .error("worker failed kind=\(kind, privacy: .public) domain=\(ns.domain, privacy: .public) code=\(ns.code, privacy: .public) texts=\(texts, privacy: .public) chars=\(chars, privacy: .public)")
        let dir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs/MailTrans", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let file = dir.appendingPathComponent("worker-failures.log")
        let stamp = ISO8601DateFormatter().string(from: Date())
        if let data = ("\(stamp) \(line)\n").data(using: .utf8) {
            if let handle = try? FileHandle(forWritingTo: file) {
                defer { try? handle.close() }
                _ = try? handle.seekToEnd()
                try? handle.write(contentsOf: data)
            } else {
                try? data.write(to: file, options: .atomic)
            }
        }
    }
    static func emit(_ result: TranslationOutput, code: Int32) -> Never {
        if let data = try? JSONEncoder().encode(result) {
            FileHandle.standardOutput.write(data)
            FileHandle.standardOutput.write(Data([10]))
        }
        exit(code)
    }
    static func main() async {
        if CommandLine.arguments.dropFirst() == ["--model-status"] {
            let availability = LanguageAvailability(preferredStrategy: .lowLatency)
            let target = Locale.Language(identifier: "zh-Hans")
            func label(_ status: LanguageAvailability.Status) -> String {
                switch status {
                case .installed: return "installed"
                case .supported: return "supported"
                case .unsupported: return "unsupported"
                @unknown default: return "unknown"
                }
            }
            let status = label(await availability.status(from: Locale.Language(identifier: "en"), to: target))
            var languages: [[String: String]] = []
            for language in await availability.supportedLanguages {
                let pair = await availability.status(from: language, to: target)
                guard pair == .installed || pair == .supported else { continue }
                languages.append(["source": language.minimalIdentifier, "status": label(pair)])
            }
            languages.sort { ($0["source"] ?? "") < ($1["source"] ?? "") }
            // Setup is read-only: never consume MIME input or initiate a translation.
            let result: [String: Any] = ["source": "en", "target": "zh-Hans", "status": status, "languages": languages]
            if let data = try? JSONSerialization.data(withJSONObject: result) {
                FileHandle.standardOutput.write(data)
                FileHandle.standardOutput.write(Data([10]))
            }
            return
        }
        var textCount = 0
        var charCount = 0
        do {
            let bytes = FileHandle.standardInput.readDataToEndOfFile()
            guard bytes.count <= 2_000_000 else { throw ProviderFailure.badRequest }
            let input = try JSONDecoder().decode(TranslationInput.self, from: bytes)
            textCount = input.texts.count
            charCount = input.texts.reduce(0) { $0 + $1.count }
            let providers: [String: any TranslationProvider] = ["apple-local": AppleLocalProvider()]
            guard let provider = providers[input.provider ?? "apple-local"] else { throw ProviderFailure.unavailableProvider }
            let text = try await provider.translate(input)
            emit(TranslationOutput(provider: provider.identifier, translations: text), code: 0)
        } catch ProviderFailure.missingModel(let source, let target) {
            logFailure(ProviderFailure.missingModel(source, target), texts: textCount, chars: charCount)
            emit(TranslationOutput(provider: "apple-local", errorCode: "model_missing", message: "需要先下载本地翻译语言包。", source: source, target: target), code: 2)
        } catch ProviderFailure.unsupportedLanguage(let source, let target) {
            logFailure(ProviderFailure.unsupportedLanguage(source, target), texts: textCount, chars: charCount)
            emit(TranslationOutput(provider: "apple-local", errorCode: "unsupported_language", message: "苹果本地翻译暂不支持此语言组合。", source: source, target: target), code: 3)
        } catch ProviderFailure.unavailableProvider {
            logFailure(ProviderFailure.unavailableProvider, texts: textCount, chars: charCount)
            emit(TranslationOutput(provider: "", errorCode: "provider_unavailable", message: "此翻译引擎尚未接入。"), code: 4)
        } catch {
            // Identity only (domain/code/type + request shape). Never echo source text or framework descriptions.
            logFailure(error, texts: textCount, chars: charCount)
            emit(TranslationOutput(provider: "apple-local", errorCode: "translation_failed", message: "本地翻译未完成，原文已保留。"), code: 1)
        }
    }
}
