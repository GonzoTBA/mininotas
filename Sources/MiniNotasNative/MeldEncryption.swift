import CommonCrypto
import CryptoKit
import Foundation
import Security

enum MeldEncryption {
    enum EncryptionError: LocalizedError {
        case invalidFile
        case unsupportedVersion
        case invalidPasswordOrCorruptFile
        case randomGenerationFailed
        case keyDerivationFailed
        case encryptionFailed

        var errorDescription: String? {
            switch self {
            case .invalidFile: "El archivo cifrado no tiene un formato válido."
            case .unsupportedVersion: "Esta versión de archivo cifrado no es compatible todavía."
            case .invalidPasswordOrCorruptFile: "La contraseña no es correcta o el archivo está dañado."
            case .randomGenerationFailed: "No se pudieron generar datos aleatorios seguros."
            case .keyDerivationFailed: "No se pudo derivar la clave de cifrado."
            case .encryptionFailed: "No se pudo cifrar el contenido."
            }
        }
    }

    private struct Envelope: Codable {
        let version: String
        let hint: String?
        let encodedData: String
    }

    private static let version = "2.0"
    private static let iterations: UInt32 = 210_000
    private static let vectorLength = 16
    private static let saltLength = 16
    private static let tagLength = 16
    private static let keyLength = 32

    static func decrypt(_ data: Data, password: String) throws -> String {
        let envelope: Envelope
        do {
            envelope = try JSONDecoder().decode(Envelope.self, from: data)
        } catch {
            throw EncryptionError.invalidFile
        }
        guard envelope.version == version else { throw EncryptionError.unsupportedVersion }
        guard let payload = Data(base64Encoded: envelope.encodedData),
              payload.count >= vectorLength + saltLength + tagLength else { throw EncryptionError.invalidFile }

        let vector = payload.prefix(vectorLength)
        let salt = payload.dropFirst(vectorLength).prefix(saltLength)
        let encrypted = payload.dropFirst(vectorLength + saltLength).dropLast(tagLength)
        let tag = payload.suffix(tagLength)
        let key = SymmetricKey(data: try deriveKey(password: password, salt: Data(salt)))
        guard let nonce = try? AES.GCM.Nonce(data: vector),
              let sealedBox = try? AES.GCM.SealedBox(nonce: nonce, ciphertext: encrypted, tag: tag),
              let plaintext = try? AES.GCM.open(sealedBox, using: key),
              let result = String(data: plaintext, encoding: .utf8) else {
            throw EncryptionError.invalidPasswordOrCorruptFile
        }
        return result
    }

    static func encrypt(_ plaintext: String, password: String) throws -> Data {
        let vector = try randomData(length: vectorLength)
        let salt = try randomData(length: saltLength)
        let key = SymmetricKey(data: try deriveKey(password: password, salt: salt))
        let input = Data(plaintext.utf8)
        guard let nonce = try? AES.GCM.Nonce(data: vector),
              let sealedBox = try? AES.GCM.seal(input, using: key, nonce: nonce) else {
            throw EncryptionError.encryptionFailed
        }
        let payload = vector + salt + sealedBox.ciphertext + sealedBox.tag
        let envelope = Envelope(version: version, hint: "", encodedData: payload.base64EncodedString())
        return try JSONEncoder().encode(envelope)
    }

    private static func deriveKey(password: String, salt: Data) throws -> Data {
        let passwordBytes = Array(password.utf8)
        var key = [UInt8](repeating: 0, count: keyLength)
        let status = passwordBytes.withUnsafeBytes { passwordPointer in
            salt.withUnsafeBytes { saltPointer in
                CCKeyDerivationPBKDF(
                    CCPBKDFAlgorithm(kCCPBKDF2),
                    passwordPointer.baseAddress?.assumingMemoryBound(to: Int8.self), passwordBytes.count,
                    saltPointer.baseAddress?.assumingMemoryBound(to: UInt8.self), salt.count,
                    CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA512), iterations,
                    &key, key.count
                )
            }
        }
        guard status == kCCSuccess else { throw EncryptionError.keyDerivationFailed }
        return Data(key)
    }

    private static func randomData(length: Int) throws -> Data {
        var bytes = [UInt8](repeating: 0, count: length)
        guard SecRandomCopyBytes(kSecRandomDefault, length, &bytes) == errSecSuccess else {
            throw EncryptionError.randomGenerationFailed
        }
        return Data(bytes)
    }
}
