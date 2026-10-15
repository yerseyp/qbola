// C9.11 · Transferencia de adjuntos peer-to-peer (camino Nearby).

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:qbola/core/errors/domain_errors.dart';
import 'package:qbola/domain/contracts/blob_channel.dart';
import 'package:qbola/domain/contracts/file_transfer.dart';
import 'package:qbola/infra/crypto/libsodium_crypto_provider.dart';
import 'package:qbola/infra/crypto/sodium_loader.dart';
import 'package:qbola/infra/transfer/peer_file_transfer.dart';

import '../../support/crypto_test_support.dart';

/// Canal en memoria: guarda los blobs por `dirección|objectId`.
final class _MemoryBlobChannel implements BlobChannel {
  final Map<String, Uint8List> objects = <String, Uint8List>{};
  final List<String> sentTo = <String>[];
  final List<String> fetchedFrom = <String>[];

  String _key(String address, String objectIdHex) => '$address|$objectIdHex';

  @override
  Future<void> send({
    required String peerAddress,
    required String objectIdHex,
    required Uint8List bytes,
    FileUploadProgress? onProgress,
  }) async {
    sentTo.add(peerAddress);
    objects[_key(peerAddress, objectIdHex)] = Uint8List.fromList(bytes);
    onProgress?.call(bytes.length, bytes.length);
  }

  @override
  Future<Uint8List> fetch({
    required String peerAddress,
    required String objectIdHex,
    FileDownloadProgress? onProgress,
  }) async {
    fetchedFrom.add(peerAddress);
    final Uint8List? bytes = objects[_key(peerAddress, objectIdHex)];
    if (bytes == null) {
      throw StateError('objeto ausente');
    }
    onProgress?.call(bytes.length, bytes.length);
    return bytes;
  }
}

void main() {
  late LibsodiumCryptoProvider crypto;
  late _MemoryBlobChannel channel;

  final Uint8List recipientHint = Uint8List.fromList(
    List<int>.filled(16, 7),
  );

  PeerFileTransfer transfer() => PeerFileTransfer(
    channel: channel,
    crypto: crypto,
    resolvePeerAddress: (Uint8List hint) =>
        hint.isNotEmpty && hint[0] == 7 ? '10.0.0.9:5555' : null,
  );

  setUpAll(() async {
    final sodium = await loadSodiumSumo(libraryPath: resolveLibsodiumPath());
    crypto = LibsodiumCryptoProvider(sodium);
  });

  setUp(() => channel = _MemoryBlobChannel());

  final Uint8List data = Uint8List.fromList(
    List<int>.generate(1000, (int i) => i & 0xFF),
  );

  test('upload cifra, envía al peer y devuelve el descriptor', () async {
    final attachment = await transfer().upload(
      bytes: data,
      name: 'foto.jpg',
      mimeType: 'image/jpeg',
      recipientHint: recipientHint,
    );

    expect(attachment.sizeBytes, 1000);
    expect(attachment.mimeType, 'image/jpeg');
    expect(attachment.name, 'foto.jpg');
    expect(attachment.objectId, hasLength(16));
    expect(attachment.fileKey, hasLength(32));
    expect(channel.sentTo.single, '10.0.0.9:5555');

    // El peer solo recibe ciphertext: nunca el contenido en claro.
    final Uint8List stored = channel.objects.values.single;
    expect(stored, isNot(equals(data)));
    expect(stored.length, greaterThan(data.length));
  });

  test('roundtrip: download descifra y devuelve el archivo original', () async {
    final t = transfer();
    final attachment = await t.upload(
      bytes: data,
      name: 'foto.jpg',
      mimeType: 'image/jpeg',
      recipientHint: recipientHint,
    );

    final Uint8List downloaded = await t.download(attachment);
    expect(downloaded, data);
    expect(channel.fetchedFrom.single, '10.0.0.9:5555');
  });

  test('upload rechaza un archivo vacío', () async {
    await expectLater(
      transfer().upload(
        bytes: Uint8List(0),
        name: 'x',
        mimeType: 'text/plain',
        recipientHint: recipientHint,
      ),
      throwsA(isA<StorageFailure>()),
    );
  });

  test('upload rechaza un hint de destinatario inválido', () async {
    await expectLater(
      transfer().upload(
        bytes: data,
        name: 'x',
        mimeType: 'text/plain',
        recipientHint: Uint8List(8),
      ),
      throwsA(isA<StorageFailure>()),
    );
  });

  test('upload sin peer cerca falla', () async {
    await expectLater(
      transfer().upload(
        bytes: data,
        name: 'x',
        mimeType: 'text/plain',
        recipientHint: Uint8List.fromList(List<int>.filled(16, 1)),
      ),
      throwsA(isA<StorageFailure>()),
    );
  });

  test('download sin peer cerca falla', () async {
    final t = transfer();
    final attachment = await t.upload(
      bytes: data,
      name: 'foto.jpg',
      mimeType: 'image/jpeg',
      recipientHint: recipientHint,
    );
    final other = PeerFileTransfer(
      channel: channel,
      crypto: crypto,
      resolvePeerAddress: (_) => null,
    );
    await expectLater(
      other.download(attachment),
      throwsA(isA<StorageFailure>()),
    );
  });
}
