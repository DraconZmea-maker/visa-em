import Foundation
import AppKit
import Vision

guard CommandLine.arguments.count == 2,
      let image = NSImage(contentsOfFile: CommandLine.arguments[1]),
      let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
    fatalError("Simulator screenshot is missing")
}
let request = VNRecognizeTextRequest()
request.recognitionLevel = .accurate
request.recognitionLanguages = ["ru-RU", "en-US"]
try VNImageRequestHandler(cgImage: cg).perform([request])
let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
let screen = lines.joined(separator: " ").uppercased()
print("Simulator screen: \(screen)")
guard screen.contains("ЭМИЛЮКС") || (screen.contains("ВИЗА") && screen.contains("ГРАЖДАН")) else {
    fatalError("The simulator did not display the real app interface")
}
guard !screen.contains("НЕ УДАЛОСЬ") && !screen.contains("ЗАГРУЗКА ПРИЛОЖЕНИЯ") else {
    fatalError("Simulator displays an error or loading screen")
}
