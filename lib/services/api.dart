/// Calls to the Ghostpointer server. Thin: no decisions here, only HTTP.
library;

import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../core/sealed_box.dart';
import '../core/sse.dart';

class ApiError implements Exception {
  const ApiError(this.message, {this.isSignedOut = false, this.isKeyTaken = false});
  final String message;
  final bool isSignedOut;

  /// This phone's key belongs to another sign-in: make a new one.
  final bool isKeyTaken;
  @override
  String toString() => message;
}

class ListenDocument {
  const ListenDocument({required this.id, required this.name});
  final String id;
  final String name;
}

class AgentChat {
  const AgentChat({required this.id, required this.title, required this.updatedAt});
  final String id;
  final String title;
  final DateTime? updatedAt;
}

class Api {
  Api({required this.server, required this.token, http.Client? client}) : _client = client ?? http.Client();
  final String server;
  final String token;
  final http.Client _client;

  Map<String, String> get _headers => {'authorization': 'Bearer $token', 'content-type': 'application/json'};

  Future<Map<String, dynamic>> _json(Future<http.Response> request, String what) async {
    final http.Response response;
    try {
      response = await request.timeout(const Duration(seconds: 20));
    } on TimeoutException {
      throw ApiError("Couldn't reach Ghostpointer ($what timed out).");
    } catch (_) {
      throw ApiError("Couldn't reach Ghostpointer. Check your connection.");
    }
    final body = _decode(response.body);
    if (response.statusCode == 401) throw const ApiError('Sign in again.', isSignedOut: true);
    if (body['keyTaken'] == true) throw const ApiError('This phone needs a new key.', isKeyTaken: true);
    if (response.statusCode >= 300) throw ApiError(body['error'] is String ? body['error'] as String : "Couldn't $what (${response.statusCode}).");
    return body;
  }

  static Map<String, dynamic> _decode(String text) {
    try {
      final value = jsonDecode(text);
      return value is Map<String, dynamic> ? value : {};
    } catch (_) {
      return {};
    }
  }

  // ---------------------------------------------------------------- sign-in (no token yet)

  static Future<({String requestId, String pollSecret})> startSignIn(String server, String email) async {
    final response = await http.post(Uri.parse('$server/v1/auth/start'), headers: {'content-type': 'application/json'}, body: jsonEncode({'email': email})).timeout(const Duration(seconds: 20));
    final body = _decode(response.body);
    if (response.statusCode >= 300) throw ApiError(body['error'] is String ? body['error'] as String : "Couldn't send the email (${response.statusCode}).");
    return (requestId: body['requestId'] as String, pollSecret: body['pollSecret'] as String);
  }

  /// Sign-in with Clerk: a page to open in the browser, then poll as for an email link. Null when
  /// this server has no Clerk sign-in (email only).
  static Future<({String requestId, String pollSecret, Uri signInUrl})?> startClerkSignIn(String server) async {
    final response = await http.post(Uri.parse('$server/v1/auth/clerk/start'), headers: {'content-type': 'application/json'}).timeout(const Duration(seconds: 20));
    if (response.statusCode == 503) return null;
    final body = _decode(response.body);
    if (response.statusCode >= 300) throw ApiError(body['error'] is String ? body['error'] as String : "Couldn't start signing in (${response.statusCode}).");
    final url = Uri.tryParse((body['signInUrl'] as String?) ?? '');
    // Only ever open this server's own sign-in page.
    if (url == null || url.origin != Uri.parse(server).origin || url.path != '/auth/clerk') throw const ApiError("The sign-in page isn't on this server, so it wasn't opened.");
    return (requestId: body['requestId'] as String, pollSecret: body['pollSecret'] as String, signInUrl: url);
  }

  /// Ends this sign-in on the server (its paired devices go with it).
  Future<void> signOut() async {
    try {
      await _client.post(Uri.parse('$server/v1/auth/sign-out'), headers: _headers).timeout(const Duration(seconds: 10));
    } catch (_) {
      // Offline: forgotten on this phone anyway; the desktop can remove it too.
    }
  }

  /// The session token once the link in the email was opened; null while waiting.
  static Future<({String token, String email})?> pollSignIn(String server, String requestId, String pollSecret, String deviceName) async {
    final response = await http
        .post(Uri.parse('$server/v1/auth/poll'), headers: {'content-type': 'application/json'}, body: jsonEncode({'requestId': requestId, 'pollSecret': pollSecret, 'deviceName': deviceName}))
        .timeout(const Duration(seconds: 20));
    final body = _decode(response.body);
    if (response.statusCode >= 300) throw ApiError(body['error'] is String ? body['error'] as String : "Couldn't sign in (${response.statusCode}).");
    if (body['status'] == 'signed-in') return (token: body['sessionToken'] as String, email: (body['email'] as String?) ?? '');
    if (body['status'] == 'expired') throw const ApiError('That sign-in link expired. Try again.');
    return null;
  }

  // ---------------------------------------------------------------- Remote

  /// Registers this phone (its public key); returns its device id.
  Future<String> registerPhone(String name, String publicKey) async {
    final body = await _json(_client.put(Uri.parse('$server/v1/remote/devices/self'), headers: _headers, body: jsonEncode({'kind': 'phone', 'name': name, 'publicKey': publicKey})), 'set up this phone');
    return (body['device'] as Map)['id'] as String;
  }

  /// Pairs with the desktop whose code was scanned; returns the desktop as the server knows it.
  Future<({String id, String name, String publicKey})> claimPairing(String code, String phoneId) async {
    final body = await _json(_client.post(Uri.parse('$server/v1/remote/pairings/claim'), headers: _headers, body: jsonEncode({'code': code, 'phoneId': phoneId})), 'pair');
    final desktop = body['desktop'] as Map;
    return (id: desktop['id'] as String, name: desktop['name'] as String, publicKey: desktop['publicKey'] as String);
  }

  Future<void> unpair(String desktopId, String phoneId) async {
    await _json(_client.delete(Uri.parse('$server/v1/remote/pairs/$desktopId/$phoneId'), headers: _headers), 'unpair');
  }

  Future<void> send({required String from, required String to, required SealedBox sealed}) async {
    await _json(_client.post(Uri.parse('$server/v1/remote/messages'), headers: _headers, body: jsonEncode({'from': from, 'to': to, 'sealed': sealed.toJson()})), 'reach your computer');
  }

  Future<void> acknowledge(String device, List<String> ids) async {
    if (ids.isEmpty) return;
    await _json(_client.post(Uri.parse('$server/v1/remote/messages/ack'), headers: _headers, body: jsonEncode({'device': device, 'ids': ids})), 'clear messages');
  }

  /// This phone's live stream of events (event name, decoded data) until it closes.
  Stream<(String, Map<String, dynamic>)> stream(String device) async* {
    final request = http.Request('GET', Uri.parse('$server/v1/remote/stream?device=$device'))..headers.addAll({'authorization': 'Bearer $token', 'accept': 'text/event-stream'});
    final http.StreamedResponse response;
    try {
      response = await _client.send(request).timeout(const Duration(seconds: 20));
    } catch (_) {
      throw const ApiError("Couldn't reach Ghostpointer. Check your connection.");
    }
    if (response.statusCode == 401) throw const ApiError('Sign in again.', isSignedOut: true);
    if (response.statusCode == 404) throw const ApiError('This phone was unpaired.');
    if (response.statusCode >= 300) throw ApiError("Couldn't connect (${response.statusCode}).");
    var buffer = '';
    // No heartbeat for a minute means the connection quietly died.
    await for (final chunk in response.stream.transform(utf8.decoder).timeout(const Duration(seconds: 60))) {
      final step = advanceSse(buffer, chunk);
      buffer = step.buffer;
      for (final message in step.messages) {
        yield (message.event, _decode(message.data));
      }
    }
  }

  // ---------------------------------------------------------------- Chats (agent tasks)

  /// Chats that include an agent task, newest first.
  Future<List<AgentChat>> agentChats() async {
    final body = await _json(_client.get(Uri.parse('$server/v1/conversations'), headers: _headers), 'load your tasks');
    final list = body['conversations'];
    return list is List
        ? list.whereType<Map>().where((chat) => chat['hasAgent'] == true).map((chat) => AgentChat(id: chat['id'] as String, title: (chat['title'] as String?) ?? 'Task', updatedAt: DateTime.tryParse((chat['updatedAt'] as String?) ?? ''))).toList()
        : [];
  }

  Future<Map<String, dynamic>> conversation(String id) => _json(_client.get(Uri.parse('$server/v1/conversations/$id'), headers: _headers), 'load this task');

  Future<List<Map<String, String>>> fillProcessInputs(String processId, String text) async {
    final body = await _json(_client.post(Uri.parse('$server/v1/processes/$processId/fill'), headers: _headers, body: jsonEncode({'text': text})), 'read those details');
    final rows = body['rows'];
    return rows is List ? rows.whereType<Map>().map((row) => {for (final entry in row.entries) if (entry.key is String && entry.value is String) entry.key as String: entry.value as String}).toList() : [];
  }

  // ---------------------------------------------------------------- Listen

  /// A short-lived speech-to-text address: audio goes from this phone straight to it, never through our server.
  Future<Uri> listenTranscriptionUrl() async {
    final body = await _json(_client.post(Uri.parse('$server/v1/stt-token?purpose=listen'), headers: _headers), 'start listening');
    final url = Uri.tryParse((body['websocketUrl'] as String?) ?? '');
    if (url == null || url.scheme != 'wss') throw const ApiError("Couldn't start listening.");
    return url;
  }

  /// The documents uploaded for Listen (on the computer), to answer from.
  Future<List<ListenDocument>> listenDocuments() async {
    final body = await _json(_client.get(Uri.parse('$server/v1/documents'), headers: _headers), 'load your documents');
    final list = body['documents'];
    return list is List
        ? list.whereType<Map>().where((document) => document['id'] is String && document['name'] is String).map((document) => ListenDocument(id: document['id'] as String, name: document['name'] as String)).toList()
        : [];
  }

  /// An answer, as its text arrives. Counts as a question.
  Stream<String> listenAnswer(Map<String, Object> body) async* {
    final request = http.Request('POST', Uri.parse('$server/v1/listen/answer'))
      ..headers.addAll({..._headers, 'accept': 'text/event-stream'})
      ..body = jsonEncode(body);
    final response = await _client.send(request).timeout(const Duration(seconds: 30));
    if (response.statusCode == 401) throw const ApiError('Sign in again.', isSignedOut: true);
    if (response.statusCode >= 300) {
      final error = _decode(await response.stream.bytesToString());
      throw ApiError(error['error'] is String ? error['error'] as String : "Couldn't get an answer (${response.statusCode}).");
    }
    var buffer = '';
    await for (final chunk in response.stream.transform(utf8.decoder)) {
      final step = advanceSse(buffer, chunk);
      buffer = step.buffer;
      for (final message in step.messages) {
        final data = _decode(message.data);
        if (data['type'] == 'text' && data['text'] is String) yield data['text'] as String;
        if (data['type'] == 'error') throw ApiError(data['message'] is String ? data['message'] as String : "Couldn't get an answer.");
      }
    }
  }

  /// A step screenshot from Chats (needs this phone's sign-in).
  String attachmentUrl(String id) => '$server/v1/attachments/$id';
  Map<String, String> get authorization => {'authorization': 'Bearer $token'};

  void close() => _client.close();
}
