import 'package:flutter_test/flutter_test.dart';
import 'package:qbola/domain/models/connectivity.dart';
import 'package:qbola/domain/models/enums.dart';
import 'package:qbola/domain/policy/attachment_download_policy.dart';

const ConnectivityState _wifi = ConnectivityState(
  kind: ConnectivityKind.wifi,
  hasInternet: true,
);

const ConnectivityState _mobile = ConnectivityState(
  kind: ConnectivityKind.mobile,
  hasInternet: true,
  isMetered: true,
);

AttachmentFetch _decide({
  required MessageContentType type,
  required int size,
  bool local = false,
  ConnectivityState connectivity = _wifi,
}) => decideAttachmentFetch(
  contentType: type,
  sizeBytes: size,
  hasLocalCopy: local,
  connectivity: connectivity,
);

void main() {
  test('con copia local nunca se toca la red', () {
    expect(
      _decide(
        type: MessageContentType.image,
        size: 49 * 1024 * 1024,
        local: true,
      ),
      AttachmentFetch.cached,
    );
    expect(
      _decide(
        type: MessageContentType.document,
        size: 100,
        local: true,
        connectivity: _mobile,
      ),
      AttachmentFetch.cached,
    );
  });

  test('imagen pequeña en Wi-Fi se descarga sola', () {
    expect(
      _decide(type: MessageContentType.image, size: 512 * 1024),
      AttachmentFetch.auto,
    );
  });

  test('imagen grande en Wi-Fi espera al usuario', () {
    expect(
      _decide(type: MessageContentType.image, size: 5 * 1024 * 1024),
      AttachmentFetch.manual,
    );
  });

  test('en datos móviles solo se auto-descarga una imagen muy pequeña', () {
    expect(
      _decide(
        type: MessageContentType.image,
        size: 200 * 1024,
        connectivity: _mobile,
      ),
      AttachmentFetch.auto,
    );
    expect(
      _decide(
        type: MessageContentType.image,
        size: 1024 * 1024,
        connectivity: _mobile,
      ),
      AttachmentFetch.manual,
    );
  });

  test('documentos, vídeo, audio, contacto y texto nunca son automáticos', () {
    for (final MessageContentType type in <MessageContentType>[
      MessageContentType.document,
      MessageContentType.video,
      MessageContentType.audio,
      MessageContentType.contact,
      MessageContentType.text,
    ]) {
      expect(
        _decide(type: type, size: 1024),
        AttachmentFetch.manual,
        reason: '$type no debe descargarse solo',
      );
    }
  });

  test('sin internet nada se descarga solo', () {
    expect(
      _decide(
        type: MessageContentType.image,
        size: 1024,
        connectivity: ConnectivityState.offline,
      ),
      AttachmentFetch.manual,
    );
  });
}
