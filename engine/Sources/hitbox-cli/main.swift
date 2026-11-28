import Foundation
import HitboxCore

struct Arguments {
    let positional: [String]
    let options: [String: String]
    let flags: Set<String>

    init(_ argv: [String]) {
        var positional: [String] = [], options: [String: String] = [:], flags: Set<String> = []
        var i = 0
        while i < argv.count {
            let a = argv[i]
            if a.hasPrefix("--") {
                if i + 1 < argv.count, !argv[i + 1].hasPrefix("--") { options[a] = argv[i + 1]; i += 2; continue }
                flags.insert(a)
            } else {
                positional.append(a)
            }
            i += 1
        }
        self.positional = positional
        self.options = options
        self.flags = flags
    }

    func value(_ name: String) -> String? { options[name] }
    func has(_ name: String) -> Bool { flags.contains(name) }
}

let usage = """
hitbox-cli: models and the benchmark for Hitbox

  build   [--tatoeba path] [--out dir] [--char-order 7] [--vocabulary 60000]
  bench   synthetic|aalto [--models dir] [--variants V0,V2,...] [--limit n] [--json out]
  latency [--models dir]
  try     "words to decode" [--models dir] [--mode wordEnd|keystroke] [--config file] [--explain]
  export-web [--out site/public/model.bin] [--fixtures site/tests/parity.json] [--words 20000]
"""

let args = Arguments(Array(CommandLine.arguments.dropFirst()))
do {
    switch args.positional.first {
    case "build": try BuildCommand.run(args)
    case "try": try TryCommand.run(args)
    case "bench": try BenchCommand.run(args)
    case "latency": try LatencyCommand.run(args)
    case "export-web": try ExportWeb.run(args)
    default: print(usage)
    }
} catch {
    FileHandle.standardError.write("error: \(error)\n".data(using: .utf8)!)
    exit(1)
}
