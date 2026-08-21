//
//  DeviceSession.swift
//  Explorer
//
//  The token this device puts in every location post, and the account it
//  belongs to.
//
//  setCLLocationi.php authorises a request one of two ways. With a token it
//  resolves the sender itself - `$pid = $tokenUser` - and the pid in the body
//  is only a claim it checks against. Without one it falls back to
//  validPerson($pid), which asks nothing more than whether that row exists.
//  That fallback is stage one of two, and stage two deletes it. A build that
//  never sends a token does not fail loudly when that happens: the endpoint
//  returns an empty list and the app goes quiet. This file is what stops that.
//
//  Ported from ESwiftExplorer's DeviceSession, with the async API rewritten
//  as completion handlers - Swift concurrency does not back-deploy to iOS 12.
//

import Foundation

enum DeviceSession {

    private static let service = "com.pqr.explorer.session"
    private static let account = "device"

    private struct Stored: Codable {
        let pid: Int
        let token: String
        let name: String
    }

    // MARK: - What the rest of the app asks for

    /// Empty until this device has signed in. The endpoint still accepts that
    /// today, which is the only reason an unsigned build works at all.
    static var token: String { current?.token ?? "" }

    /// The account this device posts as. Zero means nobody has signed in.
    ///
    /// This is what replaces `eye`, a constant compiled into the binary. A
    /// hardcoded id makes every install claim the same person, and two devices
    /// claiming one person lose each other's rows to the unique key on
    /// (user_id, rec_at) without any error being raised.
    static var pid: Int { current?.pid ?? 0 }

    static var name: String { current?.name ?? "" }

    static var isIdentified: Bool { pid > 0 }

    // MARK: - Signing in

    /// POSTs to appAuth.php and keeps what comes back. The completion runs on
    /// the main queue, because every caller here is about to touch the screen.
    static func signIn(name: String,
                       password: String,
                       urlPath: String,
                       completion: @escaping (Result<Int, SignInError>) -> Void) {

        func finish(_ r: Result<Int, SignInError>) {
            DispatchQueue.main.async { completion(r) }
        }

        guard let url = URL(string: urlPath + "/appAuth.php") else {
            return finish(.failure(.malformed))
        }

        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.httpBody = try? JSONSerialization.data(
            withJSONObject: ["action": "login", "name": name, "password": password])

        URLSession.shared.dataTask(with: request) { data, _, error in
            if let error = error { return finish(.failure(.unreachable(error.localizedDescription))) }
            guard let data = data,
                  let body = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            else { return finish(.failure(.unreadable)) }

            // The server says no with {"ok":false,"error":...} and 401. It is
            // deliberately one message for a wrong name and a wrong password,
            // so this passes it through rather than guessing which it was.
            if (body["ok"] as? Bool) != true {
                return finish(.failure(.refused((body["error"] as? String) ?? "the server refused the sign in")))
            }
            guard let pid = body["pid"] as? Int, pid > 0,
                  let token = body["token"] as? String, !token.isEmpty
            else { return finish(.failure(.unreadable)) }

            save(Stored(pid: pid, token: token, name: (body["name"] as? String) ?? name))
            finish(.success(pid))
        }.resume()
    }

    static func signOut() {
        SecItemDelete(baseQuery() as CFDictionary)
    }

    enum SignInError: Error {
        case malformed
        case unreachable(String)
        case unreadable
        case refused(String)

        var readable: String {
            switch self {
            case .malformed:            return "That server address cannot be used."
            case .unreachable(let why): return "The server could not be reached.\n\(why)"
            case .unreadable:           return "The server's answer could not be read."
            case .refused(let why):     return why
            }
        }
    }

    // MARK: - Keychain

    private static var current: Stored? {
        var query = baseQuery()
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return try? JSONDecoder().decode(Stored.self, from: data)
    }

    private static func save(_ stored: Stored) {
        guard let data = try? JSONEncoder().encode(stored) else { return }
        let query = baseQuery()

        if SecItemCopyMatching(query as CFDictionary, nil) == errSecSuccess {
            SecItemUpdate(query as CFDictionary,
                          [kSecValueData as String: data] as CFDictionary)
        } else {
            var insert = query
            insert[kSecValueData as String] = data
            SecItemAdd(insert as CFDictionary, nil)
        }
    }

    private static func baseQuery() -> [String: Any] {
        return [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            // AfterFirstUnlock, not the WhenUnlocked default. This app posts
            // locations from the background with the screen off, and a token
            // it cannot read while locked would fail exactly when the walk is
            // being recorded.
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock
        ]
    }
}
