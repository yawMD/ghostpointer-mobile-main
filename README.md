# Ghostpointer for your phone

The Flutter app (iOS and Android) that follows the Ghostpointer agent on your computer: see what it's doing, answer its questions, approve what it wants to send, and stop it, from anywhere. It talks only to the Ghostpointer backend (the ghostpointer-backend-main repo); everything between the phone and the computer is sealed on the two devices. The protocol and security notes live with the desktop app's docs (remote-protocol.md).

```bash
flutter pub get
flutter test
flutter analyze
flutter run            # a simulator or a connected phone
```

- Pair: on the computer, open Agents → Your phone → Pair a phone and scan the code. On the simulator (no camera), copy the development link shown under the code and tap "Paste a pairing link".
- Development server: the simulator reaches `http://127.0.0.1:8787`. Debug builds offer "Use the development token" on the sign-in screen (the server only accepts it on the same computer).
- Layout: `lib/core/` is pure and tested (sealing, protocol, the phone model reducer, SSE parsing); `lib/services/` are thin wrappers (HTTP, secure storage, the live link); `lib/screens/` are the screens.
- Black and white only, like the desktop app.
