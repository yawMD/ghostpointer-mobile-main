/// End-to-end sealing between the user's desktop and this phone: the same scheme as the desktop's
/// frontend/src/core/sealed-box.ts (purpose "remote"), so each opens what the other seals.
///
/// key = HKDF-SHA256(DH(ephemeral, recipient) ‖ DH(sender, recipient), info), then AES-256-GCM with
/// the same info as associated data. info = "ghostpointer-remote-v1|epk|sender|recipient".
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

/// An X25519 key pair as base64url raw keys (no padding), like the desktop's JWK x and d.
class KeyPairStrings {
  const KeyPairStrings({required this.publicKey, required this.privateKey});
  final String publicKey;
  final String privateKey;

  Map<String, String> toJson() => {'publicKey': publicKey, 'privateKey': privateKey};
  static KeyPairStrings? fromJson(Object? value) {
    if (value is! Map) return null;
    final publicKey = value['publicKey'];
    final privateKey = value['privateKey'];
    return publicKey is String && privateKey is String ? KeyPairStrings(publicKey: publicKey, privateKey: privateKey) : null;
  }
}

class SealedBox {
  const SealedBox({required this.epk, required this.nonce, required this.ciphertext});
  final String epk;
  final String nonce;

  /// Ciphertext followed by the 16-byte GCM tag.
  final String ciphertext;

  Map<String, Object> toJson() => {'v': 1, 'epk': epk, 'nonce': nonce, 'ciphertext': ciphertext};
  static SealedBox? fromJson(Object? value) {
    if (value is! Map || value['v'] != 1) return null;
    final epk = value['epk'];
    final nonce = value['nonce'];
    final ciphertext = value['ciphertext'];
    return epk is String && nonce is String && ciphertext is String ? SealedBox(epk: epk, nonce: nonce, ciphertext: ciphertext) : null;
  }
}

final _publicKeyPattern = RegExp(r'^[A-Za-z0-9_-]{43}$');
bool isPublicKey(String value) => _publicKeyPattern.hasMatch(value);

String base64UrlNoPad(List<int> bytes) => base64Url.encode(bytes).replaceAll('=', '');
Uint8List base64UrlDecodeLoose(String text) => base64Url.decode(base64Url.normalize(text));

final _x25519 = X25519();
final _hkdf = Hkdf(hmac: Hmac.sha256(), outputLength: 32);
final _aes = AesGcm.with256bits();

Future<KeyPairStrings> newKeyPair() async {
  final pair = await _x25519.newKeyPair();
  final data = await pair.extract();
  return KeyPairStrings(publicKey: base64UrlNoPad(data.publicKey.bytes), privateKey: base64UrlNoPad(data.bytes));
}

Future<SimpleKeyPair> _keyPairOf(KeyPairStrings pair) => _x25519.newKeyPairFromSeed(base64UrlDecodeLoose(pair.privateKey));
SimplePublicKey _publicKeyOf(String key) => SimplePublicKey(base64UrlDecodeLoose(key), type: KeyPairType.x25519);

Future<List<int>> _dh(KeyPairStrings mine, String theirs) async =>
    (await _x25519.sharedSecretKey(keyPair: await _keyPairOf(mine), remotePublicKey: _publicKeyOf(theirs))).extractBytes();

List<int> _info(String epk, String sender, String recipient) => utf8.encode('ghostpointer-remote-v1|$epk|$sender|$recipient');

Future<SecretKey> _derive(List<int> ikm, List<int> info) => _hkdf.deriveKey(secretKey: SecretKey(ikm), nonce: const <int>[], info: info);

/// Seals [plaintext] from [sender] to [recipientPublicKey]. [ephemeral] and [nonce] are fresh for every
/// message (passed in so tests can be exact); [sealFresh] supplies them.
Future<SealedBox> seal({
  required String plaintext,
  required KeyPairStrings sender,
  required String recipientPublicKey,
  required KeyPairStrings ephemeral,
  required List<int> nonce,
}) async {
  final info = _info(ephemeral.publicKey, sender.publicKey, recipientPublicKey);
  final ikm = [...await _dh(ephemeral, recipientPublicKey), ...await _dh(sender, recipientPublicKey)];
  final key = await _derive(ikm, info);
  final box = await _aes.encrypt(utf8.encode(plaintext), secretKey: key, nonce: nonce, aad: info);
  return SealedBox(epk: ephemeral.publicKey, nonce: base64UrlNoPad(nonce), ciphertext: base64UrlNoPad([...box.cipherText, ...box.mac.bytes]));
}

Future<SealedBox> sealFresh({required String plaintext, required KeyPairStrings sender, required String recipientPublicKey}) async =>
    seal(plaintext: plaintext, sender: sender, recipientPublicKey: recipientPublicKey, ephemeral: await newKeyPair(), nonce: _aes.newNonce());

/// The plaintext, or null if the box wasn't sealed by that sender to this recipient (or was changed).
Future<String?> open(SealedBox box, KeyPairStrings recipient, String senderPublicKey) async {
  try {
    if (!isPublicKey(box.epk) || !isPublicKey(senderPublicKey)) return null;
    final info = _info(box.epk, senderPublicKey, recipient.publicKey);
    final ikm = [...await _dh(recipient, box.epk), ...await _dh(recipient, senderPublicKey)];
    final key = await _derive(ikm, info);
    final bytes = base64UrlDecodeLoose(box.ciphertext);
    if (bytes.length < 17) return null;
    final sealed = SecretBox(bytes.sublist(0, bytes.length - 16), nonce: base64UrlDecodeLoose(box.nonce), mac: Mac(bytes.sublist(bytes.length - 16)));
    return utf8.decode(await _aes.decrypt(sealed, secretKey: key, aad: info));
  } catch (_) {
    return null;
  }
}

/// HMAC-SHA256(secret, "ghostpointer-pair-v1|" + phone key), base64url: proves this phone scanned the
/// QR code (the secret never goes to the server). Same as the desktop's pairingProof.
Future<String> pairingProof(String secret, String phonePublicKey) async {
  final mac = await Hmac.sha256().calculateMac(utf8.encode('ghostpointer-pair-v1|$phonePublicKey'), secretKey: SecretKey(base64UrlDecodeLoose(secret)));
  return base64UrlNoPad(mac.bytes);
}
