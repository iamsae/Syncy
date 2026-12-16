import 'dart:convert';
import 'dart:typed_data';

import 'package:dsrp/dsrp.dart' show AuthenticationFailure, Server, User;
import 'package:flutter_test/flutter_test.dart';
import 'package:syncy/pairing_parameters.dart';
import 'package:syncy/sync_service.dart';

void main() {
  group('group secret encoding', () {
    test('round-trips 128-bit secrets through the displayed code', () {
      final secret = Uint8List.fromList(
        List<int>.generate(16, (index) => (index * 17) & 0xff),
      );

      final code = encodeCode(secret);

      expect(code.replaceAll('-', ''), hasLength(26));
      expect(decodeCode(code), orderedEquals(secret));
    });

    test('accepts case and separators but rejects malformed codes', () {
      final secret = Uint8List.fromList(List<int>.filled(16, 0xa5));
      final code = encodeCode(secret);

      expect(decodeCode(code.toLowerCase().replaceAll('-', ' ')),
          orderedEquals(secret));
      expect(decodeCode('too-short'), isNull);
      expect(decodeCode(List<String>.filled(26, 'U').join()), isNull);
    });
  });

  group('six-digit PAKE', () {
    test('authenticates with the current code', () async {
      await _verifyCode('482915', expectedSuccess: true);
    });

    test('rejects an incorrect code', () async {
      await _verifyCode('482916', expectedSuccess: false);
    });
  });
}

Future<void> _verifyCode(
  String enteredCode, {
  required bool expectedSuccess,
}) async {
  final userId = Uint8List.fromList(utf8.encode('syncy:test-room'));
  final hostCode = Uint8List.fromList(utf8.encode('482915'));
  final enteredPassword = Uint8List.fromList(utf8.encode(enteredCode));
  final verifier = await User.createSaltedVerificationKeyFromBytes(
    userIdBytes: userId,
    passwordBytes: hostCode,
    generator: BigInt.from(pairingSrpGenerator),
    safePrime: pairingSrpSafePrime,
  );
  final server = Server(
    userId: 'syncy:test-room',
    salt: verifier.salt,
    verifierKey: verifier.key,
    generator: BigInt.from(pairingSrpGenerator),
    safePrime: pairingSrpSafePrime,
  );
  final challenge = await server.createChallenge();
  final user = await User.fromUserCredsBytesAndChallenge(
    userIdBytes: Uint8List.fromList(userId),
    passwordBytes: enteredPassword,
    challenge: challenge,
  );
  final proof = user.getUserSessionVerifiers();

  try {
    final serverProof = await server.verifySession(
      ephemeralUserPublicKey: proof.ephemeralUserPublicKey,
      userSessionKeyVerifier: proof.sessionKeyVerifier,
    );
    if (!expectedSuccess) {
      fail('The server accepted an incorrect code.');
    }
    await user.verifySession(serverProof);
    expect(user.sessionKey, orderedEquals(server.sessionKey!));
  } on AuthenticationFailure {
    if (expectedSuccess) {
      rethrow;
    }
  } finally {
    userId.fillRange(0, userId.length, 0);
    hostCode.fillRange(0, hostCode.length, 0);
    enteredPassword.fillRange(0, enteredPassword.length, 0);
    verifier.erase();
    challenge.erase();
    proof.erase();
  }
}
