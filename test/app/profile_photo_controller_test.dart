import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:qbola/app/profile_photo_controller.dart';
import 'package:qbola/domain/models/profile_photo.dart';
import 'package:qbola/infra/storage/profile_photo_store.dart';

Uint8List _bytes(int seed, [int length = 16]) =>
    Uint8List.fromList(List<int>.generate(length, (int i) => (seed + i) & 0xFF));

void main() {
  late Directory dir;
  late ProfilePhotoStore store;
  late ProfilePhotoController controller;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('qbola-photo-');
    store = ProfilePhotoStore(dir);
    controller = ProfilePhotoController(store: store);
  });

  tearDown(() {
    if (dir.existsSync()) {
      dir.deleteSync(recursive: true);
    }
  });

  test('arranca sin foto y compartiendo con mis contactos', () async {
    await controller.load();

    expect(controller.hasPhoto, isFalse);
    expect(controller.photo, isNull);
    expect(controller.visibility, PhotoVisibility.contacts);
  });

  test('setPhoto guarda la foto y la recupera tras recargar', () async {
    final Uint8List photo = _bytes(1);
    await controller.setPhoto(photo);

    expect(controller.photo, equals(photo));

    final ProfilePhotoController reloaded = ProfilePhotoController(store: store);
    await reloaded.load();
    expect(reloaded.photo, equals(photo));
  });

  test('removePhoto borra la foto', () async {
    await controller.setPhoto(_bytes(1));
    await controller.removePhoto();

    expect(controller.hasPhoto, isFalse);
    final ProfilePhotoController reloaded = ProfilePhotoController(store: store);
    await reloaded.load();
    expect(reloaded.photo, isNull);
  });

  test('la visibilidad se persiste entre arranques', () async {
    await controller.setVisibility(PhotoVisibility.selected);
    await controller.setSelectedContacts(<String>{'c1', 'c2'});

    final ProfilePhotoController reloaded = ProfilePhotoController(store: store);
    await reloaded.load();
    expect(reloaded.visibility, PhotoVisibility.selected);
    expect(reloaded.selectedContacts, <String>{'c1', 'c2'});
  });

  test('recipientsAmong respeta la política', () async {
    await controller.setPhoto(_bytes(1));
    final List<String> all = <String>['c1', 'c2', 'c3'];

    // Por defecto se comparte con los contactos.
    expect(controller.recipientsAmong(all), all, reason: 'contacts por defecto');

    await controller.setVisibility(PhotoVisibility.nobody);
    expect(controller.recipientsAmong(all), isEmpty, reason: 'nadie');

    await controller.setVisibility(PhotoVisibility.contacts);
    expect(controller.recipientsAmong(all), all);

    await controller.setSelectedContacts(<String>{'c2'});
    await controller.setVisibility(PhotoVisibility.selected);
    expect(controller.recipientsAmong(all), <String>['c2']);

    // Un elegido que ya no es contacto no recibe nada.
    await controller.setSelectedContacts(<String>{'c2', 'fantasma'});
    expect(controller.recipientsAmong(all), <String>['c2']);
  });

  test('sin foto no hay destinatarios aunque la política comparta', () async {
    await controller.setVisibility(PhotoVisibility.contacts);

    expect(controller.recipientsAmong(<String>['c1']), isEmpty);
  });

  test('markSent recuerda a quién se envió la foto actual', () async {
    await controller.setVisibility(PhotoVisibility.contacts);
    await controller.setPhoto(_bytes(1));

    expect(controller.wasSentTo('c1'), isFalse);
    await controller.markSent(<String>['c1']);
    expect(controller.wasSentTo('c1'), isTrue);
    expect(controller.wasSentTo('c2'), isFalse);
  });

  test('wasSentTo sobrevive a recargar el estado desde el disco', () async {
    await controller.setVisibility(PhotoVisibility.contacts);
    await controller.setPhoto(_bytes(1));
    await controller.markSent(<String>['c1']);

    // Simula un arranque nuevo: otra instancia lee el mismo almacén.
    final ProfilePhotoController reloaded = ProfilePhotoController(store: store);
    await reloaded.load();

    expect(
      reloaded.wasSentTo('c1'),
      isTrue,
      reason: 'no debe reenviarse la foto que ya se entregó',
    );
    expect(reloaded.wasSentTo('c2'), isFalse);
  });

  test('cambiar la foto invalida los envíos previos', () async {
    await controller.setPhoto(_bytes(1));
    await controller.markSent(<String>['c1']);
    expect(controller.wasSentTo('c1'), isTrue);

    await controller.setPhoto(_bytes(9));

    expect(
      controller.wasSentTo('c1'),
      isFalse,
      reason: 'la foto nueva todavía no se envió',
    );
  });

  test('absorbContactPhoto guarda y expone el avatar del contacto', () async {
    final Uint8List photo = _bytes(7);
    await controller.absorbContactPhoto('c1', photo);

    expect(controller.contactPhoto('c1'), equals(photo));

    final ProfilePhotoController reloaded = ProfilePhotoController(store: store);
    await reloaded.loadContactPhoto('c1');
    expect(reloaded.contactPhoto('c1'), equals(photo));
  });
}
