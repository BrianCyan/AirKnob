import CryptoKit
import Foundation

// Offline check for the signed XML and archive made by the pinned Sparkle tools.
// The trust anchor comes from a trusted source checkout. No Keychain access.
func refuse(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

let args = CommandLine.arguments
guard args.count == 5, let rawKey = Data(base64Encoded: args[1]),
      let key = try? Curve25519.Signing.PublicKey(rawRepresentation: rawKey),
      let feed = try? Data(contentsOf: URL(fileURLWithPath: args[2])),
      let zip = try? Data(contentsOf: URL(fileURLWithPath: args[3]), options: .mappedIfSafe)
else { refuse("Expected a public key, appcast.xml, archive and archive signature.") }

let marker = Data("<!-- sparkle-signatures:\nedSignature: ".utf8)
guard let range = feed.range(of: marker, options: .backwards),
      let footer = String(data: feed[range.upperBound...], encoding: .utf8),
      let value = footer.split(separator: "\n").first,
      footer == "\(value)\nlength: \(range.lowerBound)\n-->\n",
      let signature = Data(base64Encoded: String(value)),
      key.isValidSignature(signature, for: feed.prefix(range.lowerBound))
else { refuse("Invalid signed appcast or unexpected Sparkle footer.") }

guard let archiveSignature = Data(base64Encoded: args[4]),
      key.isValidSignature(archiveSignature, for: zip)
else { refuse("Invalid update archive signature.") }
print("Verified the feed and archive with the public key from Info.plist.")
