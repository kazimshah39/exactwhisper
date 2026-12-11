import Foundation

// Protocol fixture: read the request but never access or send its audio.
guard let line = readLine(), let data = line.data(using: .utf8),
      let request = try JSONSerialization.jsonObject(with: data) as? [String: Any],
      request["version"] as? Int == 1, request["model"] as? String == "fixed-reply" else {
    print(#"{"version":1,"error":"invalid_request"}"#)
    exit(0)
}
print(#"{"version":1,"text":"ExactWhisper catalog sample is working."}"#)
