import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Client-side End-to-End Encryption (X25519 + HKDF-SHA256 + AES-256-GCM).
///
/// Private keys are generated and stored strictly on the local device.
/// Supabase only ever receives the user's public key and opaque `e2ee:v1:...`
/// ciphertext envelopes.
class E2eeService {
  E2eeService._();

  static final E2eeService instance = E2eeService._();

  static const String prefix = 'e2ee:v1:';
  static const String _privKeyPrefix = 'l2l_e2ee_priv_v1_';
  static const String _transCachePrefix = 'l2l_e2ee_tr_v1_';

  final X25519 _x25519 = X25519();
  final AesGcm _aesGcm = AesGcm.with256bits();
  final Hkdf _hkdf = Hkdf(hmac: Hmac.sha256(), outputLength: 32);
  final Random _random = Random.secure();

  final Map<String, SimpleKeyPair> _keyPairCache = {};
  final Map<String, String> _publicKeyBase64Cache = {};
  final Map<String, ({String text, String lang, bool ambiguous})>
      _translationMemoryCache = {};

  static bool isEncrypted(String? text) =>
      text != null && text.startsWith(prefix);

  /// Loads or generates the local X25519 keypair for [userId] and returns
  /// the base64-encoded 32-byte public key to publish to `profiles.e2ee_public_key`.
  Future<String> ensurePublicKey(String userId) async {
    final cached = _publicKeyBase64Cache[userId];
    if (cached != null) return cached;

    final pair = await _getOrCreateKeyPair(userId);
    final pub = await pair.extractPublicKey();
    final encoded = base64Encode(pub.bytes);
    _publicKeyBase64Cache[userId] = encoded;
    return encoded;
  }

  Future<SimpleKeyPair> _getOrCreateKeyPair(String userId) async {
    final cached = _keyPairCache[userId];
    if (cached != null) return cached;

    final prefs = await SharedPreferences.getInstance();
    final stored = prefs.getString('$_privKeyPrefix$userId');
    SimpleKeyPair pair;
    if (stored != null && stored.isNotEmpty) {
      try {
        final seed = base64Decode(stored);
        pair = await _x25519.newKeyPairFromSeed(seed);
      } catch (_) {
        pair = await _generateAndStoreKeyPair(prefs, userId);
      }
    } else {
      pair = await _generateAndStoreKeyPair(prefs, userId);
    }
    _keyPairCache[userId] = pair;
    return pair;
  }

  Future<SimpleKeyPair> _generateAndStoreKeyPair(
    SharedPreferences prefs,
    String userId,
  ) async {
    final pair = await _x25519.newKeyPair();
    final seed = await pair.extractPrivateKeyBytes();
    await prefs.setString('$_privKeyPrefix$userId', base64Encode(seed));
    return pair;
  }

  List<int> _randomBytes(int length) =>
      List<int>.generate(length, (_) => _random.nextInt(256));

  /// Encrypts [plaintext] with a fresh random 256-bit AES-GCM message key and
  /// wraps that key for every user in [recipientPublicKeys] (map of userId -> base64 pubkey).
  /// Returns `null` if [recipientPublicKeys] is empty.
  Future<String?> encryptForRecipients({
    required String plaintext,
    required Map<String, String> recipientPublicKeys,
  }) async {
    if (recipientPublicKeys.isEmpty) return null;

    // 1. Encrypt message body with a fresh random 256-bit key.
    final msgKeyBytes = _randomBytes(32);
    final msgKey = SecretKey(msgKeyBytes);
    final msgNonce = _randomBytes(12);
    final bodyBox = await _aesGcm.encrypt(
      utf8.encode(plaintext),
      secretKey: msgKey,
      nonce: msgNonce,
    );

    // 2. Generate ephemeral X25519 keypair to wrap msgKey for each member.
    final ephemeral = await _x25519.newKeyPair();
    final ephemeralPub = await ephemeral.extractPublicKey();
    final wrappedKeys = <String, String>{};

    for (final entry in recipientPublicKeys.entries) {
      try {
        final peerPubBytes = base64Decode(entry.value.trim());
        if (peerPubBytes.length != 32) continue;
        final peerPub = SimplePublicKey(peerPubBytes, type: KeyPairType.x25519);
        final shared = await _x25519.sharedSecretKey(
          keyPair: ephemeral,
          remotePublicKey: peerPub,
        );
        final wrapKey = await _hkdf.deriveKey(
          secretKey: shared,
          info: utf8.encode('l2l-e2ee-v1:${entry.key}'),
        );
        final wrapNonce = _randomBytes(12);
        final wrappedBox = await _aesGcm.encrypt(
          msgKeyBytes,
          secretKey: wrapKey,
          nonce: wrapNonce,
        );
        wrappedKeys[entry.key] = base64Encode([
          ...wrapNonce,
          ...wrappedBox.cipherText,
          ...wrappedBox.mac.bytes,
        ]);
      } catch (_) {
        // Skip malformed recipient key.
      }
    }

    if (wrappedKeys.isEmpty) return null;

    final payload = <String, dynamic>{
      'v': 1,
      'epk': base64Encode(ephemeralPub.bytes),
      'n': base64Encode(msgNonce),
      'c': base64Encode([...bodyBox.cipherText, ...bodyBox.mac.bytes]),
      'k': wrappedKeys,
    };

    return '$prefix${base64UrlEncode(utf8.encode(jsonEncode(payload)))}';
  }

  /// Decrypts an `e2ee:v1:...` envelope using [userId]'s local X25519 private key.
  /// Returns `null` if this device does not hold a matching key or MAC verification fails.
  Future<String?> decryptEnvelope({
    required String userId,
    required String envelope,
  }) async {
    if (!isEncrypted(envelope)) return envelope;
    try {
      final raw = envelope.substring(prefix.length);
      final normalized = base64Url.normalize(raw);
      final map =
          jsonDecode(utf8.decode(base64Url.decode(normalized))) as Map<String, dynamic>;
      final epkB64 = map['epk'] as String?;
      final nonceB64 = map['n'] as String?;
      final cipherB64 = map['c'] as String?;
      final keys = (map['k'] as Map?)?.cast<String, dynamic>();
      if (epkB64 == null || nonceB64 == null || cipherB64 == null || keys == null) {
        return null;
      }
      final wrappedB64 = keys[userId] as String?;
      if (wrappedB64 == null) return null;

      final myPair = await _getOrCreateKeyPair(userId);
      final epkBytes = base64Decode(epkB64);
      final shared = await _x25519.sharedSecretKey(
        keyPair: myPair,
        remotePublicKey: SimplePublicKey(epkBytes, type: KeyPairType.x25519),
      );
      final wrapKey = await _hkdf.deriveKey(
        secretKey: shared,
        info: utf8.encode('l2l-e2ee-v1:$userId'),
      );

      final wrappedBytes = base64Decode(wrappedB64);
      if (wrappedBytes.length < 12 + 16) return null;
      final wrapNonce = wrappedBytes.sublist(0, 12);
      final wrapMac = Mac(wrappedBytes.sublist(wrappedBytes.length - 16));
      final wrapCipher = wrappedBytes.sublist(12, wrappedBytes.length - 16);

      final msgKeyBytes = await _aesGcm.decrypt(
        SecretBox(wrapCipher, nonce: wrapNonce, mac: wrapMac),
        secretKey: wrapKey,
      );

      final bodyNonce = base64Decode(nonceB64);
      final bodyBytes = base64Decode(cipherB64);
      if (bodyBytes.length < 16) return null;
      final bodyMac = Mac(bodyBytes.sublist(bodyBytes.length - 16));
      final bodyCipher = bodyBytes.sublist(0, bodyBytes.length - 16);

      final plainBytes = await _aesGcm.decrypt(
        SecretBox(bodyCipher, nonce: bodyNonce, mac: bodyMac),
        secretKey: SecretKey(msgKeyBytes),
      );
      return utf8.decode(plainBytes);
    } catch (_) {
      return null;
    }
  }

  /// Reads a locally cached ephemeral translation for an E2EE message so it
  /// never needs to be stored in Supabase or re-translated on reopen.
  Future<({String text, String lang, bool ambiguous})?> getCachedTranslation(
    String cacheKey,
  ) async {
    final mem = _translationMemoryCache[cacheKey];
    if (mem != null) return mem;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('$_transCachePrefix$cacheKey');
      if (raw == null) return null;
      final map = jsonDecode(raw) as Map<String, dynamic>;
      final entry = (
        text: (map['t'] as String?) ?? '',
        lang: (map['l'] as String?) ?? '',
        ambiguous: map['a'] == true,
      );
      if (entry.text.isEmpty) return null;
      _translationMemoryCache[cacheKey] = entry;
      return entry;
    } catch (_) {
      return null;
    }
  }

  Future<void> saveCachedTranslation(
    String cacheKey, {
    required String translatedText,
    required String detectedLang,
    required bool ambiguous,
  }) async {
    final entry = (text: translatedText, lang: detectedLang, ambiguous: ambiguous);
    _translationMemoryCache[cacheKey] = entry;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        '$_transCachePrefix$cacheKey',
        jsonEncode({'t': translatedText, 'l': detectedLang, 'a': ambiguous}),
      );
    } catch (_) {}
  }
}
