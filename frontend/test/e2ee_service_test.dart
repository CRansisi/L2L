import 'package:bhasha_bridge/core/utils/e2ee_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('E2eeService encrypts with X25519 + AES-256-GCM and decrypts only for recipients', () async {
    SharedPreferences.setMockInitialValues({});

    final service = E2eeService.instance;
    final alicePub = await service.ensurePublicKey('alice-id');
    final bobPub = await service.ensurePublicKey('bob-id');
    await service.ensurePublicKey('eve-id');

    const plaintext = 'Machan kohomada? Meeting eka 3ta.';
    final envelope = await service.encryptForRecipients(
      plaintext: plaintext,
      recipientPublicKeys: {
        'alice-id': alicePub,
        'bob-id': bobPub,
      },
    );

    expect(envelope, isNotNull);
    expect(E2eeService.isEncrypted(envelope), isTrue);
    expect(envelope!.contains('Machan'), isFalse);
    expect(envelope.contains('Meeting'), isFalse);

    final alicePlain = await service.decryptEnvelope(
      userId: 'alice-id',
      envelope: envelope,
    );
    final bobPlain = await service.decryptEnvelope(
      userId: 'bob-id',
      envelope: envelope,
    );
    final evePlain = await service.decryptEnvelope(
      userId: 'eve-id',
      envelope: envelope,
    );

    expect(alicePlain, plaintext);
    expect(bobPlain, plaintext);
    expect(evePlain, isNull);
  });
}
