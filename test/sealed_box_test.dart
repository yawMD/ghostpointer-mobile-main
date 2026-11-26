import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ghostpointer_mobile/core/sealed_box.dart';

/// The same fixed example as the desktop's frontend/test/core/remote.test.ts (VECTOR).
const desktop = KeyPairStrings(publicKey: 'pOCSkrZRwni5dyxWn1-puxPZBrRqtoyd-dwrRAn4ogk', privateKey: 'AQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQE');
const phone = KeyPairStrings(publicKey: 'zo060cy2M-x7cMF4FKXHbs0CloUFDTRHRboFhw5YfVk', privateKey: 'AgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgI');
const ephemeral = KeyPairStrings(publicKey: 'Xf7dO2vUf2-ijuFdlp1bsOpTd01Ii9r53xxuASSz7yI', privateKey: 'AwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwM');
const box = SealedBox(epk: 'Xf7dO2vUf2-ijuFdlp1bsOpTd01Ii9r53xxuASSz7yI', nonce: 'BAQEBAQEBAQEBAQE', ciphertext: 'n3VFgSysgDKjJwPqo5wN61MwuGFm-UggQIkaIHZ0wt2q');
const plaintext = '{"hello":"phone"}';

void main() {
  test('opens what the desktop sealed', () async {
    expect(await open(box, phone, desktop.publicKey), plaintext);
  });

  test('seals exactly as the desktop does', () async {
    final sealed = await seal(plaintext: plaintext, sender: desktop, recipientPublicKey: phone.publicKey, ephemeral: ephemeral, nonce: List.filled(12, 4));
    expect(sealed.toJson(), box.toJson());
  });

  test('round trips phone to desktop with fresh keys', () async {
    final sealed = await sealFresh(plaintext: 'approve', sender: phone, recipientPublicKey: desktop.publicKey);
    expect(await open(sealed, desktop, phone.publicKey), 'approve');
  });

  test('refuses a box from another sender, or one that was changed', () async {
    expect(await open(box, phone, ephemeral.publicKey), isNull);
    final changed = SealedBox(epk: box.epk, nonce: box.nonce, ciphertext: '${box.ciphertext.substring(0, 10)}A${box.ciphertext.substring(11)}');
    expect(await open(changed, phone, desktop.publicKey), isNull);
    expect(await open(box, desktop, phone.publicKey), isNull);
  });

  test('makes the same pairing proof as the desktop', () async {
    expect(await pairingProof(base64UrlNoPad(List.filled(16, 5)), phone.publicKey), 'ZOionVNsVoj12M7OOL76Me0bj5cjux7O-MuqQgDS9ko');
  });

  test('new keys are 32-byte base64url', () async {
    final pair = await newKeyPair();
    expect(isPublicKey(pair.publicKey), isTrue);
    expect(base64UrlDecodeLoose(pair.privateKey).length, 32);
    expect(jsonEncode(KeyPairStrings.fromJson(pair.toJson())!.toJson()), jsonEncode(pair.toJson()));
  });
}
