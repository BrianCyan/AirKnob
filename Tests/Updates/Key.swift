import CryptoKit
import Foundation

// Only for loopback fixtures. This is unrelated to the release Keychain item.
let key = Curve25519.Signing.PrivateKey()
let path = URL(fileURLWithPath: CommandLine.arguments[1])
try key.rawRepresentation.base64EncodedData().write(to: path)
print(key.publicKey.rawRepresentation.base64EncodedString())
