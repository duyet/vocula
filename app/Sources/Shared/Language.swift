import Foundation
import NaturalLanguage
import Speech

/// Languages are the model's ISO codes. Which ones exist comes from the engine, not from this app.
enum Language {
    static let auto = "auto"
    /// No choice, where a list can be narrowed to one.
    static let any = "any"

    /// A language's name in that language, such as "Français".
    static func name(_ code: String) -> String {
        if code == auto { return "Auto" }
        if code == any { return "Any language" }
        let locale = Locale(identifier: code)
        let name = locale.localizedString(forLanguageCode: code) ?? code
        return name.prefix(1).uppercased(with: locale) + name.dropFirst()
    }

    /// Apple's recognizer, only when this device can run it without sending audio away.
    /// Burmese, Khmer, Lao, Swahili and Tagalog have none.
    static func recognizer(_ code: String) -> SFSpeechRecognizer? {
        guard let identifier = regions[code],
              let recognizer = SFSpeechRecognizer(locale: Locale(identifier: identifier)),
              recognizer.supportsOnDeviceRecognition
        else { return nil }
        return recognizer
    }

    /// The region whose accent stands for a language.
    static let regions = [
        "ar": "ar-SA", "da": "da-DK", "de": "de-DE", "el": "el-GR", "en": "en-US", "es": "es-ES",
        "fi": "fi-FI", "fr": "fr-FR", "he": "he-IL", "hi": "hi-IN", "id": "id-ID", "it": "it-IT",
        "ja": "ja-JP", "ko": "ko-KR", "ms": "ms-MY", "nl": "nl-NL", "no": "nb-NO", "pl": "pl-PL",
        "pt": "pt-BR", "ru": "ru-RU", "sv": "sv-SE", "th": "th-TH", "tr": "tr-TR", "vi": "vi-VN",
        "zh": "zh-CN",
    ]

    /// The language of typed text, chosen among `codes`. Nil when there is too little to judge.
    /// Swahili and Tagalog are not recognised, which is why the choice can be changed by hand.
    static func detect(_ text: String, among codes: [String]) -> String? {
        // Chinese, Japanese and Korean say a lot in a few characters.
        let dense = text.unicodeScalars.contains {
            switch $0.value {
            case 0x3040...0x30FF, 0x3400...0x9FFF, 0xAC00...0xD7AF: true  // Kana, Han, Hangul; not emoji.
            default: false
            }
        }
        guard text.count >= (dense ? 3 : 12) else { return nil }
        let recognizer = NLLanguageRecognizer()
        recognizer.languageConstraints = codes.flatMap { code -> [NLLanguage] in
            switch code {
            case "zh": [.simplifiedChinese, .traditionalChinese]
            case "no": [.norwegian]
            default: [NLLanguage(rawValue: code)]
            }
        }
        recognizer.processString(text)
        guard let found = recognizer.dominantLanguage?.rawValue else { return nil }
        let code = found.hasPrefix("zh") ? "zh" : found == "nb" ? "no" : found
        return codes.contains(code) ? code : nil
    }

    /// The device's own language, if the model speaks it.
    static func device(among codes: [String]) -> String {
        let code = Locale.current.language.languageCode?.identifier ?? "en"
        let mine = code == "nb" ? "no" : code == "fil" ? "tl" : code
        return codes.contains(mine) ? mine : "en"
    }
}
