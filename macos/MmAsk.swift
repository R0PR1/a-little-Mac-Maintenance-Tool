import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// What a question can be about, and the checks that answer it.
enum Topic: String, CaseIterable {
    case disk, speed, packages, backup, agents, cloud, security, updates, battery, everything, other

    var meaning: String {
        switch self {
        case .disk: return "disk space, storage, full disk, large files"
        case .speed: return "slow Mac, memory, heat, fan, performance"
        case .packages: return "Homebrew packages, formulae, casks"
        case .backup: return "backups, Time Machine, losing files"
        case .agents: return "AI coding agents: Claude Code, Codex, Gemini, Cursor, Antigravity, Hermes, Ollama"
        case .cloud: return "cloud command-line tools: AWS, Azure, Google Cloud, GitHub, Terraform, kubectl, Docker, Vercel, Stripe"
        case .security: return "security, encryption, FileVault, protection, theft, viruses"
        case .updates: return "what to update in general, macOS updates"
        case .battery: return "battery, charge"
        case .everything: return "general state of the Mac, what to do first, what is wrong"
        case .other: return "anything that is not about the state of this Mac: weather, news, cooking, code"
        }
    }

    /// Labels from `mm status`. Empty means that mm cannot answer.
    var checks: [String] {
        switch self {
        case .disk: return ["Disk"]
        case .speed: return ["Memory", "Thermal", "Disk"]
        case .packages: return ["Homebrew", "Formulae", "Casks"]
        case .backup: return ["Time Machine"]
        case .agents: return ["AI agents"]
        case .cloud: return ["Cloud CLIs"]
        case .security: return ["FileVault", "SIP", "Gatekeeper", "macOS updates", "Claude access", "Codex access", "Cursor access"]
        case .updates: return ["macOS updates", "Formulae", "Casks", "AI agents", "Cloud CLIs"]
        case .battery: return ["Battery"]
        case .everything: return ["*"]
        case .other: return []
        }
    }
}

struct AskError: LocalizedError {
    var errorDescription: String?
}

/// Apple's on-device model only picks the topic of a question. In tests it called a Mac
/// without FileVault "secure", so it never words an answer: mm answers with its own checks.
enum MmAsk {
    static func topic(of question: String) async throws -> Topic {
        #if canImport(FoundationModels)
        if #available(macOS 26, *) {
            guard case .available = SystemLanguageModel.default.availability else {
                throw AskError(errorDescription: tr("Turn on Apple Intelligence in System Settings to ask questions.",
                                                    "Active Apple Intelligence dans Réglages Système pour poser des questions."))
            }
            let list = Topic.allCases.map { "\($0.rawValue): \($0.meaning)" }.joined(separator: "\n")
            let choice = DynamicGenerationSchema(name: "Topic", anyOf: Topic.allCases.map(\.rawValue))
            let schema = try GenerationSchema(root: choice, dependencies: [])
            let session = LanguageModelSession(instructions: "Pick the topic of a question a Mac owner asks. Topics:\n\(list)")
            let reply = try await session.respond(to: question, schema: schema, options: GenerationOptions(sampling: .greedy))
            return Topic(rawValue: try reply.content.value(String.self)) ?? .other
        }
        #endif
        throw AskError(errorDescription: tr("Questions need macOS 26 or later, or Claude or Codex in Settings.",
                                            "Les questions demandent macOS 26 ou plus récent, ou Claude ou Codex dans les Réglages."))
    }

    /// `mm-extra --ask`: question on stdin, labels of the checks that answer it on stdout.
    static func run() async -> Int32 {
        let question = String(decoding: FileHandle.standardInput.readDataToEndOfFile(), as: UTF8.self)
        do {
            print(try await topic(of: question).checks.joined(separator: "\n"))
            return 0
        } catch {
            FileHandle.standardError.write(Data("\(error.localizedDescription)\n".utf8))
            return 2
        }
    }
}
