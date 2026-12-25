import Foundation

extension KeyedDecodingContainer {
    func lenientOptionalString(forKey key: Key) -> String? {
        do {
            return try decodeIfPresent(String.self, forKey: key)
        } catch {
            return nil
        }
    }

    func lenientString(forKey key: Key, default defaultValue: String = "") -> String {
        lenientOptionalString(forKey: key) ?? defaultValue
    }

    func lenientBool(forKey key: Key, default defaultValue: Bool = false) -> Bool {
        do {
            return try decodeIfPresent(Bool.self, forKey: key) ?? defaultValue
        } catch {
            return defaultValue
        }
    }

    func lenientInt(forKey key: Key, default defaultValue: Int = 0) -> Int {
        do {
            return try decodeIfPresent(Int.self, forKey: key) ?? defaultValue
        } catch {
            return defaultValue
        }
    }

    func lenientDouble(forKey key: Key, default defaultValue: Double = 0) -> Double {
        do {
            return try decodeIfPresent(Double.self, forKey: key) ?? defaultValue
        } catch {
            return defaultValue
        }
    }

    func lenientDate(forKey key: Key) -> Date? {
        guard let text = lenientOptionalString(forKey: key) else {
            return nil
        }
        return ConductorJSON.parseDate(text)
    }

    func lenientStrings(forKey key: Key) -> [String] {
        do {
            return try decodeIfPresent([String].self, forKey: key) ?? []
        } catch {
            return []
        }
    }
}

func lenientDecode<T: Decodable, K: CodingKey>(
    _ type: T.Type,
    from container: KeyedDecodingContainer<K>,
    forKey key: K
) -> T? {
    do {
        return try container.decodeIfPresent(type, forKey: key)
    } catch {
        return nil
    }
}

func trimmedNonEmpty(_ value: String?) -> String? {
    guard let value else {
        return nil
    }
    let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? nil : trimmed
}

struct FailableDecodable<Value: Decodable>: Decodable {
    let value: Value?

    init(from decoder: Decoder) throws {
        value = try? Value(from: decoder)
    }
}
