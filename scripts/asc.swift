import CryptoKit
import Foundation

let env = ProcessInfo.processInfo.environment
let args = CommandLine.arguments
guard args.count == 3 || args.count == 4,
      let keyID = env["ASC_KEY_ID"], let issuer = env["ASC_ISSUER_ID"], let keyPath = env["ASC_KEY_PATH"]
else {
    FileHandle.standardError.write(Data("usage: asc METHOD PATH [JSON], with ASC_KEY_ID, ASC_ISSUER_ID, and ASC_KEY_PATH set\n".utf8))
    exit(2)
}

func base64URL(_ data: Data) -> String {
    data.base64EncodedString()
        .replacingOccurrences(of: "+", with: "-")
        .replacingOccurrences(of: "/", with: "_")
        .replacingOccurrences(of: "=", with: "")
}

let key = try P256.Signing.PrivateKey(
    pemRepresentation: String(contentsOfFile: (keyPath as NSString).expandingTildeInPath, encoding: .utf8))
let now = Int(Date().timeIntervalSince1970)
let header = base64URL(try JSONSerialization.data(withJSONObject: ["alg": "ES256", "kid": keyID, "typ": "JWT"]))
let claims = base64URL(try JSONSerialization.data(withJSONObject: [
    "iss": issuer, "iat": now, "exp": now + 1200, "aud": "appstoreconnect-v1",
]))
let signature = base64URL(try key.signature(for: Data("\(header).\(claims)".utf8)).rawRepresentation)

var request = URLRequest(url: URL(string: "https://api.appstoreconnect.apple.com" + args[2])!)
request.httpMethod = args[1]
request.setValue("Bearer \(header).\(claims).\(signature)", forHTTPHeaderField: "Authorization")
if args.count == 4 {
    request.httpBody = Data(args[3].utf8)
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
}

let (data, response) = try await URLSession.shared.data(for: request)
FileHandle.standardOutput.write(data)
let status = (response as? HTTPURLResponse)?.statusCode ?? 0
if !(200..<300).contains(status) {
    FileHandle.standardError.write(Data("\nasc: \(args[1]) \(args[2]) returned HTTP \(status)\n".utf8))
    exit(1)
}
