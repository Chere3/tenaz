import CryptoKit
import Foundation

/// The file name `scripts/tts/serve.py` gives a rendered line in `<audio cache>/live`
/// (`sha256(model|voice|speed|text)`, speed with two decimals). Lets a drill find the WAV Tena just
/// spoke and measure its pitch. A miss is normal (system-voice fallback, or never rendered).
public enum LiveAudioKey {
    public static func fileName(text: String, voice: String, speed: Double = 0.95) -> String {
        let key = "\(VoiceCast.model)|\(voice)|\(String(format: "%.2f", speed))|\(text)"
        return SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined() + ".wav"
    }
}
