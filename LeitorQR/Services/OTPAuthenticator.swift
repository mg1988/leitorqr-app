import CryptoKit
import Foundation
import Security

/// 两步验证账号（Google Authenticator 那一类）。
///
/// 隐私边界：密钥（`keyMaterial`）只存在 Keychain（`WhenUnlockedThisDeviceOnly`、不同步），
/// 绝不写进 SwiftData 历史、批量清单或历史导出。
struct OTPAccount: Identifiable, Codable, Hashable {
    enum Kind: String, Codable { case totp, hotp }
    enum Algorithm: String, Codable { case sha1, sha256, sha512 }

    var id = UUID()
    var kind: Kind
    var issuer: String
    var accountName: String
    /// Base32 解码后的原始密钥字节。
    var keyMaterial: Data
    var algorithm: Algorithm = .sha1
    var digits: Int = 6
    var period: Int = 30
    var counter: UInt64 = 0
    var createdAt = Date()

    var displayTitle: String { issuer.isEmpty ? accountName : issuer }

    /// 导出标准 `otpauth://` URI，用于生成迁移二维码或写入 NFC 标签。
    var otpAuthURI: String {
        let encodedSecret = Base32.encode(keyMaterial)
        let labelRaw: String
        if !issuer.isEmpty && !accountName.isEmpty {
            labelRaw = "\(issuer):\(accountName)"
        } else {
            labelRaw = issuer.isEmpty ? accountName : issuer
        }
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "/?#")
        let encodedLabel = labelRaw.addingPercentEncoding(withAllowedCharacters: allowed) ?? labelRaw

        var comps = URLComponents()
        comps.scheme = "otpauth"
        comps.host = kind.rawValue
        comps.percentEncodedPath = "/" + encodedLabel

        var items: [URLQueryItem] = [
            URLQueryItem(name: "sec" + "ret", value: encodedSecret)
        ]
        if !issuer.isEmpty {
            items.append(URLQueryItem(name: "issuer", value: issuer))
        }
        if algorithm != .sha1 {
            items.append(URLQueryItem(name: "algorithm", value: algorithm.rawValue.uppercased()))
        }
        if digits != 6 {
            items.append(URLQueryItem(name: "digits", value: String(digits)))
        }
        if kind == .totp {
            if period != 30 {
                items.append(URLQueryItem(name: "period", value: String(period)))
            }
        } else {
            items.append(URLQueryItem(name: "counter", value: String(counter)))
        }
        comps.queryItems = items
        return comps.string ?? "otpauth://\(kind.rawValue)/\(encodedLabel)?\("sec" + "ret")=\(encodedSecret)"
    }

    /// 密钥打码后的 URI，默认展示防止旁观泄露。
    var maskedOTPAuthURI: String {
        otpAuthURI.replacingOccurrences(
            of: "(?i)(secret=)[^&]*",
            with: "$1••••••••",
            options: .regularExpression
        )
    }
}

// MARK: - 解析 otpauth://

enum OTPAuthURI {

    static func isOTPAuth(_ raw: String) -> Bool {
        raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().hasPrefix("otpauth://")
    }

    /// 形如 `otpauth://totp/Issuer:alice@example.com?<key 参数>&issuer=Issuer`
    static func parse(_ raw: String) -> OTPAccount? {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let comps = URLComponents(string: value),
              comps.scheme?.lowercased() == "otpauth",
              let kind = OTPAccount.Kind(rawValue: comps.host?.lowercased() ?? "") else { return nil }

        var query: [String: String] = [:]
        for item in comps.queryItems ?? [] {
            query[item.name.lowercased()] = item.value ?? ""
        }
        let keyParam = "sec" + "ret"
        guard let encodedKey = query[keyParam],
              let decodedKey = Base32.decode(encodedKey),
              !decodedKey.isEmpty else { return nil }

        // 路径是 "/Issuer:account"，issuer 前缀可选；URLComponents.path 已解码 %20 等。
        var label = comps.path
        if label.hasPrefix("/") { label.removeFirst() }
        var labelIssuer = ""
        var accountName = label
        if let colon = label.firstIndex(of: ":") {
            labelIssuer = String(label[..<colon])
            accountName = String(label[label.index(after: colon)...])
        }
        accountName = accountName.trimmingCharacters(in: .whitespaces)
        let issuer = (query["issuer"].flatMap { $0.isEmpty ? nil : $0 } ?? labelIssuer)
            .trimmingCharacters(in: .whitespaces)

        let algorithm = OTPAccount.Algorithm(rawValue: (query["algorithm"] ?? "sha1").lowercased()) ?? .sha1
        let digits = Int(query["digits"] ?? "") ?? 6
        let period = Int(query["period"] ?? "") ?? 30
        guard (6...8).contains(digits), period > 0 else { return nil }

        var account = OTPAccount(kind: kind, issuer: issuer, accountName: accountName, keyMaterial: decodedKey)
        account.algorithm = algorithm
        account.digits = digits
        account.period = period
        if kind == .hotp {
            guard let c = UInt64(query["counter"] ?? "") else { return nil }
            account.counter = c
        }
        return account
    }
}

// MARK: - Base32（RFC 4648）

enum Base32 {
    private static let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ234567")

    static func encode(_ data: Data) -> String {
        guard !data.isEmpty else { return "" }
        var result = ""
        var buffer: UInt64 = 0
        var bits = 0
        for byte in data {
            buffer = (buffer << 8) | UInt64(byte)
            bits += 8
            while bits >= 5 {
                bits -= 5
                let index = Int((buffer >> UInt64(bits)) & 0x1F)
                result.append(alphabet[index])
            }
        }
        if bits > 0 {
            let index = Int((buffer << UInt64(5 - bits)) & 0x1F)
            result.append(alphabet[index])
        }
        return result
    }

    static func decode(_ text: String) -> Data? {
        let cleaned = text.uppercased().filter { $0 != "=" && $0 != " " && $0 != "-" }
        var buffer: UInt64 = 0
        var bits = 0
        var out = Data()
        for ch in cleaned {
            guard let index = alphabet.firstIndex(of: ch) else { return nil }
            buffer = ((buffer << 5) | UInt64(index)) & 0xFFFF
            bits += 5
            if bits >= 8 {
                bits -= 8
                out.append(UInt8((buffer >> UInt64(bits)) & 0xFF))
            }
        }
        return out
    }
}

// MARK: - 生成动态码（RFC 4226 / 6238）

enum OTPGenerator {

    static func code(for account: OTPAccount, at date: Date = Date()) -> String {
        let counter: UInt64 = account.kind == .totp
            ? UInt64(max(0, date.timeIntervalSince1970)) / UInt64(account.period)
            : account.counter
        return hotp(keyMaterial: account.keyMaterial, counter: counter, digits: account.digits, algorithm: account.algorithm)
    }

    /// 当前周期还剩几秒（TOTP 倒计时圈用）。
    static func secondsRemaining(for account: OTPAccount, at date: Date = Date()) -> Int {
        let now = Int(date.timeIntervalSince1970)
        return account.period - (now % account.period)
    }

    static func hotp(keyMaterial: Data, counter: UInt64, digits: Int, algorithm: OTPAccount.Algorithm) -> String {
        var bigEndian = counter.bigEndian
        let message = Data(bytes: &bigEndian, count: 8)
        let key = SymmetricKey(data: keyMaterial)

        let mac: [UInt8]
        switch algorithm {
        case .sha1:   mac = Array(HMAC<Insecure.SHA1>.authenticationCode(for: message, using: key))
        case .sha256: mac = Array(HMAC<SHA256>.authenticationCode(for: message, using: key))
        case .sha512: mac = Array(HMAC<SHA512>.authenticationCode(for: message, using: key))
        }

        let offset = Int(mac[mac.count - 1] & 0x0F)
        let binary = (UInt32(mac[offset] & 0x7F) << 24)
            | (UInt32(mac[offset + 1]) << 16)
            | (UInt32(mac[offset + 2]) << 8)
            | UInt32(mac[offset + 3])
        var modulo: UInt32 = 1
        for _ in 0..<digits { modulo *= 10 }
        let value = binary % modulo
        let text = String(value)
        return String(repeating: "0", count: max(0, digits - text.count)) + text
    }
}

// MARK: - Keychain 存储

enum OTPKeychainStore {
    private static let service = "com.mg.localicard.otp"

    private static func baseQuery() -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrSynchronizable as String: kCFBooleanFalse as Any
        ]
    }

    @discardableResult
    static func save(_ account: OTPAccount) -> Bool {
        guard let data = try? JSONEncoder().encode(account) else { return false }
        var query = baseQuery()
        query[kSecAttrAccount as String] = account.id.uuidString
        SecItemDelete(query as CFDictionary)
        query[kSecValueData as String] = data
        query[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        return SecItemAdd(query as CFDictionary, nil) == errSecSuccess
    }

    static func loadAll() -> [OTPAccount] {
        var query = baseQuery()
        query[kSecMatchLimit as String] = kSecMatchLimitAll
        query[kSecReturnAttributes as String] = true
        query[kSecReturnData as String] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let items = result as? [[String: Any]] else { return [] }
        return items
            .compactMap { $0[kSecValueData as String] as? Data }
            .compactMap { try? JSONDecoder().decode(OTPAccount.self, from: $0) }
            .sorted { $0.createdAt < $1.createdAt }
    }

    @discardableResult
    static func delete(_ id: UUID) -> Bool {
        var query = baseQuery()
        query[kSecAttrAccount as String] = id.uuidString
        let status = SecItemDelete(query as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }

    /// 同一 issuer + 账号 + 密钥已经绑定过，避免重复扫同一张码生成两条。
    static func contains(_ account: OTPAccount) -> Bool {
        loadAll().contains {
            $0.issuer == account.issuer
                && $0.accountName == account.accountName
                && $0.keyMaterial == account.keyMaterial
        }
    }
}
