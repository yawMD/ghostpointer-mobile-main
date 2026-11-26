/// What this phone remembers, in the iOS Keychain / Android Keystore: the sign-in, its private key
/// and the desktop it's paired with (whose key came straight from the QR code).
library;

import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../core/sealed_box.dart';

class Session {
  const Session({required this.server, required this.token, required this.email});
  final String server;
  final String token;
  final String email;
  Map<String, String> toJson() => {'server': server, 'token': token, 'email': email};
}

class PairedDesktop {
  const PairedDesktop({required this.id, required this.name, required this.publicKey, required this.phoneId});
  final String id;
  final String name;
  final String publicKey;

  /// This phone's device id on the server.
  final String phoneId;
  Map<String, String> toJson() => {'id': id, 'name': name, 'publicKey': publicKey, 'phoneId': phoneId};
}

/// This device only: never synced to iCloud Keychain or restored onto another phone from a backup.
const _storage = FlutterSecureStorage(
  iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock_this_device, synchronizable: false),
);
const _sessionKey = 'session';
const _keyPairKey = 'remote-key';
const _desktopKey = 'paired-desktop';
const _counterKey = 'command-counter';
const _listenNoticeKey = 'listen-notice-accepted';

Future<bool> hasAcceptedListenNotice() async => await _storage.read(key: _listenNoticeKey) == 'yes';
Future<void> acceptListenNotice() => _storage.write(key: _listenNoticeKey, value: 'yes');

Future<int> loadCommandCounter() async => int.tryParse(await _storage.read(key: _counterKey) ?? '') ?? 0;
Future<void> saveCommandCounter(int value) => _storage.write(key: _counterKey, value: '$value');

/// This phone's key was taken by another sign-in (or is being replaced): the next one is new.
Future<void> forgetKeyPair() => _storage.delete(key: _keyPairKey);

Map<String, dynamic>? _read(String? text) {
  if (text == null) return null;
  try {
    final value = jsonDecode(text);
    return value is Map<String, dynamic> ? value : null;
  } catch (_) {
    return null;
  }
}

Future<Session?> loadSession() async {
  final value = _read(await _storage.read(key: _sessionKey));
  if (value == null || value['server'] is! String || value['token'] is! String) return null;
  return Session(server: value['server'] as String, token: value['token'] as String, email: (value['email'] as String?) ?? '');
}

Future<void> saveSession(Session session) => _storage.write(key: _sessionKey, value: jsonEncode(session.toJson()));

/// This phone's key pair: made once, never leaves the phone.
Future<KeyPairStrings> loadOrCreateKeyPair() async {
  final stored = KeyPairStrings.fromJson(_read(await _storage.read(key: _keyPairKey)));
  if (stored != null) return stored;
  final created = await newKeyPair();
  await _storage.write(key: _keyPairKey, value: jsonEncode(created.toJson()));
  return created;
}

Future<PairedDesktop?> loadPairedDesktop() async {
  final value = _read(await _storage.read(key: _desktopKey));
  if (value == null) return null;
  final id = value['id'], name = value['name'], publicKey = value['publicKey'], phoneId = value['phoneId'];
  return id is String && name is String && publicKey is String && phoneId is String ? PairedDesktop(id: id, name: name, publicKey: publicKey, phoneId: phoneId) : null;
}

Future<void> savePairedDesktop(PairedDesktop desktop) => _storage.write(key: _desktopKey, value: jsonEncode(desktop.toJson()));
Future<void> forgetPairedDesktop() => _storage.delete(key: _desktopKey);

/// Signing out forgets the desktop too (it was paired on that account).
Future<void> signOut() async {
  await _storage.delete(key: _sessionKey);
  await _storage.delete(key: _desktopKey);
}
