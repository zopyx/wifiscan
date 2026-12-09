// Screen recorder used to produce the App Review 2.1 screen recording.
//
// Records the main display with AVCaptureScreenInput, launches the app under
// test a few seconds into the recording (so the recording begins with a launch)
// and stops after a fixed duration.
//
// Usage: AirScanRecorder --out <file.mov> --seconds 80 [--app <path.app>]
//                       [--delay 6] [--args demo-flow,other]
//
// Screen Recording authorization is requested by the system on first capture;
// the bundle identifier in Info.plist is what TCC remembers.

import AVFoundation
import AppKit

final class Recorder: NSObject, AVCaptureFileOutputRecordingDelegate {
    let output = AVCaptureMovieFileOutput()
    var finished = false
    var failure: String?

    func fileOutput(_ output: AVCaptureFileOutput,
                    didFinishRecordingTo outputFileURL: URL,
                    from connections: [AVCaptureConnection],
                    error: Error?) {
        if let error { failure = error.localizedDescription }
        finished = true
    }
}

func arg(_ name: String) -> String? {
    let args = CommandLine.arguments
    guard let i = args.firstIndex(of: name), i + 1 < args.count else { return nil }
    return args[i + 1]
}

let outPath = arg("--out") ?? "recording.mov"
let seconds = Double(arg("--seconds") ?? "80") ?? 80
let launchDelay = Double(arg("--delay") ?? "6") ?? 6
let appPath = arg("--app")
let appArgs = (arg("--args") ?? "").split(separator: ",").map(String.init)

let outURL = URL(fileURLWithPath: outPath)
try? FileManager.default.removeItem(at: outURL)
try? FileManager.default.createDirectory(at: outURL.deletingLastPathComponent(),
                                         withIntermediateDirectories: true)

let session = AVCaptureSession()
guard let screen = AVCaptureScreenInput(displayID: CGMainDisplayID()) else {
    print("✗ no screen capture input available")
    exit(2)
}
screen.minFrameDuration = CMTime(value: 1, timescale: 30)
screen.capturesCursor = true
screen.capturesMouseClicks = true
screen.scaleFactor = 1.0

guard session.canAddInput(screen) else {
    print("✗ cannot add screen input — Screen Recording permission missing?")
    exit(3)
}
session.addInput(screen)

let recorder = Recorder()
guard session.canAddOutput(recorder.output) else {
    print("✗ cannot add file output")
    exit(4)
}
session.addOutput(recorder.output)

print("▸ starting capture → \(outPath)")
session.startRunning()
Thread.sleep(forTimeInterval: 0.6)
if !session.isRunning {
    print("✗ capture session did not start (permission denied)")
    exit(5)
}
recorder.output.startRecording(to: outURL, recordingDelegate: recorder)

let started = Date()
var launched = false
while !recorder.finished {
    RunLoop.main.run(until: Date().addingTimeInterval(0.2))
    let elapsed = Date().timeIntervalSince(started)

    if !launched, elapsed >= launchDelay, let appPath {
        launched = true
        let config = NSWorkspace.OpenConfiguration()
        config.arguments = appArgs
        config.activates = true
        NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: appPath),
                                           configuration: config) { _, error in
            if let error { print("⚠︎ launch failed: \(error.localizedDescription)") }
            else { print("▸ launched \(appPath) \(appArgs.joined(separator: " "))") }
        }
    }

    if elapsed >= seconds, recorder.output.isRecording {
        print(String(format: "▸ stopping after %.0fs", elapsed))
        recorder.output.stopRecording()
    }
}

session.stopRunning()
if let failure = recorder.failure {
    print("✗ recording failed: \(failure)")
    exit(6)
}
let size = (try? FileManager.default.attributesOfItem(atPath: outPath)[.size] as? Int) ?? nil ?? 0
print("✓ wrote \(outPath) (\(size) bytes)")
