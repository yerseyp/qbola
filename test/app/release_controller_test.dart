import 'package:flutter_test/flutter_test.dart';
import 'package:qbola/app/app_build.dart';
import 'package:qbola/app/release_controller.dart';
import 'package:qbola/domain/contracts/release_service.dart';
import 'package:qbola/domain/models/app_release.dart';

/// Servicio de releases falso: devuelve filas ya construidas.
final class _FakeService implements ReleaseService {
  _FakeService(this._rows);

  final List<AppRelease> _rows;

  @override
  Future<List<AppRelease>> recent({int limit = 20}) async => _rows;
}

const AppVersion _installed = AppVersion(name: '1.0.5', code: 4071);

AppRelease _release(int code) =>
    AppRelease(versionCode: code, versionName: '1.0.5', title: 'T', notes: '');

void main() {
  group('AppRelease · fila de PostgREST', () {
    test('parsea los campos y limpia las viñetas', () {
      final AppRelease? release = AppRelease.fromRow(<String, Object?>{
        'version_code': 4071,
        'version_name': '1.0.5',
        'title': 'Chat compacto',
        'notes': '- uno\n\n  - dos  \n',
        'apk_url': 'https://example/apk',
        'size_bytes': 1024,
        'published_at': '2026-10-08T12:00:00Z',
      });

      expect(release, isNotNull);
      expect(release!.versionCode, 4071);
      expect(release.versionName, '1.0.5');
      expect(release.bullets, <String>['uno', 'dos']);
      expect(release.sizeBytes, 1024);
      expect(release.publishedAt, isNotNull);
    });

    test('devuelve null cuando falta lo esencial', () {
      expect(AppRelease.fromRow(null), isNull);
      expect(AppRelease.fromRow('no soy una fila'), isNull);
      expect(AppRelease.fromRow(<String, Object?>{'version_code': 1}), isNull);
    });

    test('apk_url ausente queda vacío (sin descarga directa)', () {
      final AppRelease? release = AppRelease.fromRow(<String, Object?>{
        'version_code': 2,
        'version_name': '1.0.0',
        'title': 'T',
      });
      expect(release!.apkUrl, '');
      expect(release.bullets, isEmpty);
    });
  });

  group('ReleaseController', () {
    test('hay actualización si la publicada es más nueva', () async {
      final ReleaseController controller = ReleaseController(
        _FakeService(<AppRelease>[_release(5000), _release(4071)]),
        () async => _installed,
      );
      await controller.refresh();

      expect(controller.status, ReleaseStatus.ready);
      expect(controller.hasUpdate, isTrue);
      expect(controller.latest!.versionCode, 5000);
    });

    test('no hay actualización si la instalada es igual o más nueva', () async {
      final ReleaseController controller = ReleaseController(
        _FakeService(<AppRelease>[_release(4071)]),
        () async => _installed,
      );
      await controller.refresh();

      expect(controller.status, ReleaseStatus.ready);
      expect(controller.hasUpdate, isFalse);
    });

    test('sin servicio queda no disponible', () async {
      final ReleaseController controller = ReleaseController(
        null,
        () async => _installed,
      );
      await controller.refresh();

      expect(controller.status, ReleaseStatus.unavailable);
      expect(controller.releases, isEmpty);
      expect(controller.hasUpdate, isFalse);
    });

    test('sin versiones publicadas queda no disponible', () async {
      final ReleaseController controller = ReleaseController(
        _FakeService(const <AppRelease>[]),
        () async => _installed,
      );
      await controller.refresh();

      expect(controller.status, ReleaseStatus.unavailable);
      expect(controller.hasUpdate, isFalse);
    });
  });
}
