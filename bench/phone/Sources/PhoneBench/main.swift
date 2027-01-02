import Darwin
import Foundation

// phone-bench <pocket-tts|chatterbox-nano> <jobs folder> <output folder> <model folder> [perth folder]
//
// Makes the English clips of `bench/run.py --export jobs` and writes them with a speak.json that
// `bench/run.py --score` reads (docs/voice-bench.md). Speed here is a Mac's, never an iPhone's.

enum PhoneError: Error { case message(String) }

let sampleRate = 24000.0
/// Shorter than this is not speech.
let shortest = 0.3

func fail(_ text: String) -> Never {
    FileHandle.standardError.write(Data("error: \(text)\n".utf8))
    exit(1)
}

func sysctlString(_ name: String) -> String {
    var size = 0
    sysctlbyname(name, nil, &size, nil, 0)
    var buffer = [CChar](repeating: 0, count: size)
    sysctlbyname(name, &buffer, &size, nil, 0)
    return String(cString: buffer)
}

func sysctlInt(_ name: String) -> Int {
    var value: Int64 = 0
    var size = MemoryLayout<Int64>.size
    sysctlbyname(name, &value, &size, nil, 0)
    return Int(value)
}

/// The most memory this process ever held, as Activity Monitor counts it (decimal GB, as speak.py does).
func peakFootprintGb() -> Double? {
    var info = rusage_info_v4()
    let status = withUnsafeMutablePointer(to: &info) {
        $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0) }
    }
    return status == 0 ? (Double(info.ri_lifetime_max_phys_footprint) / 1e9 * 100).rounded() / 100 : nil
}

func folderGb(_ folder: URL) -> Double {
    let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.fileSizeKey])
    var total = 0
    for case let url as URL in files ?? NSEnumerator() {
        total += (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
    }
    return (Double(total) / 1e7).rounded() / 100
}

/// A 16-bit mono WAV.
func wav(_ samples: [Float]) -> Data {
    var data = Data()
    func put<T: FixedWidthInteger>(_ value: T) { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }
    let bytes = samples.count * 2
    data.append(contentsOf: Array("RIFF".utf8)); put(UInt32(36 + bytes))
    data.append(contentsOf: Array("WAVEfmt ".utf8)); put(UInt32(16)); put(UInt16(1)); put(UInt16(1))
    put(UInt32(sampleRate)); put(UInt32(sampleRate) * 2); put(UInt16(2)); put(UInt16(16))
    data.append(contentsOf: Array("data".utf8)); put(UInt32(bytes))
    for sample in samples { put(Int16(max(-1, min(1, sample)) * 32767)) }
    return data
}

let arguments = CommandLine.arguments
guard arguments.count >= 5 else {
    fail("usage: phone-bench <pocket-tts|chatterbox-nano> <jobs folder> <output folder> <model folder> [perth folder]")
}
let jobsFolder = URL(fileURLWithPath: arguments[2])
let output = URL(fileURLWithPath: arguments[3]).appendingPathComponent(arguments[1])
let modelFolder = URL(fileURLWithPath: arguments[4])
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)

let model: Model
switch arguments[1] {
case "pocket-tts":
    model = pocketTts(cache: modelFolder)
case "chatterbox-nano":
    guard arguments.count >= 6 else { fail("chatterbox-nano needs the Perth folder") }
    model = chatterboxNano(modelDirectory: modelFolder, perthDirectory: URL(fileURLWithPath: arguments[5]), work: output)
default:
    fail("unknown model \(arguments[1])")
}

let jobs = try JSONDecoder().decode([Job].self, from: Data(contentsOf: jobsFolder.appendingPathComponent("jobs.json")))
    .filter { $0.language == "en" }

let loadStart = Date()
do { try await model.load() } catch { fail("loading \(model.id): \(error)") }
let loadSeconds = Date().timeIntervalSince(loadStart)

var clips: [Clip] = []
for job in jobs {
    var clip = Clip(speaker: job.speaker, textId: job.textId, seed: job.seed)
    let start = Date()
    do {
        let (spoken, cloneSeconds) = try await model.speak(job, jobsFolder.appendingPathComponent(job.reference))
        let seconds = Date().timeIntervalSince(start)
        // A clip that is empty or nearly so is a failure, never a fast one.
        guard Double(spoken.samples.count) / sampleRate >= shortest else { throw PhoneError.message("empty: no speech") }
        try wav(spoken.samples).write(to: output.appendingPathComponent(job.file))
        clip.computeSeconds = (seconds * 100).rounded() / 100
        clip.firstAudioSeconds = spoken.firstAudioSeconds.map { (($0 + cloneSeconds) * 100).rounded() / 100 }
        clip.cloneSeconds = cloneSeconds > 0 ? (cloneSeconds * 100).rounded() / 100 : nil
    } catch {
        clip.error = "\(error)"
    }
    clip.peakProcessGb = peakFootprintGb()
    clips.append(clip)
    print("\(job.file): \(clip.error ?? "\(clip.computeSeconds ?? 0) s")")
}

struct Report: Encodable {
    let model, label, repo, revision, licence, date, runtime: String
    let computeUnits: String
    let note: String
    let machine: [String: AnyEncodable]
    let downloadGb: Double
    let loadSeconds: Double
    let peakProcessGb: Double?
    let runsPerClip: Int
    let seeds: [Int]
    let clips: [Clip]

    enum CodingKeys: String, CodingKey {
        case model, label, repo, revision, licence, date, runtime, note, machine, seeds, clips
        case computeUnits = "compute_units"
        case downloadGb = "download_gb"
        case loadSeconds = "load_seconds"
        case peakProcessGb = "peak_process_gb"
        case runsPerClip = "runs_per_clip"
    }
}

struct AnyEncodable: Encodable {
    let value: Encodable
    init(_ value: Encodable) { self.value = value }
    func encode(to encoder: Encoder) throws { try value.encode(to: encoder) }
}

let day = ISO8601DateFormatter()
day.formatOptions = [.withFullDate]
let report = Report(
    model: model.id, label: model.label, repo: model.repo, revision: model.revision, licence: model.licence,
    date: day.string(from: Date()), runtime: model.runtime, computeUnits: model.computeUnits,
    note: "Seconds are a Mac's. On a virtual Mac there is no Neural Engine, so they say nothing about an iPhone. "
        + "compute_units is what the package source asks for; Core ML does not report where each operation ran.",
    machine: [
        "chip": AnyEncodable(sysctlString("machdep.cpu.brand_string")),
        "cores": AnyEncodable(sysctlInt("hw.ncpu")),
        "memory_gb": AnyEncodable(Int((Double(sysctlInt("hw.memsize")) / Double(1 << 30)).rounded())),
        "virtual": AnyEncodable(sysctlInt("kern.hv_vmm_present") == 1),
        "macos": AnyEncodable(sysctlString("kern.osproductversion")),
    ],
    downloadGb: folderGb(model.downloadedFolder), loadSeconds: (loadSeconds * 100).rounded() / 100,
    peakProcessGb: peakFootprintGb(), runsPerClip: 1, seeds: Array(Set(jobs.map(\.seed))).sorted(), clips: clips)
let encoder = JSONEncoder()
encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
try encoder.encode(report).write(to: output.appendingPathComponent("speak.json"))

let failed = clips.filter { $0.error != nil }.count
print("\(clips.count - failed) clips made, \(failed) failed")
