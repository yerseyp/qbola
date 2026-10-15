import 'dart:io';

import 'package:flutter/material.dart';
import 'package:qbola/app/settings_controller.dart';
import 'package:qbola/domain/models/nearby_authorization.dart';
import 'package:qbola/infra/storage/settings_store.dart';
import 'package:test/test.dart';

void main() {
  late Directory directory;
  late SettingsStore store;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('qbola_settings_ctl');
    store = SettingsStore(directory);
  });

  tearDown(() async {
    if (directory.existsSync()) {
      await directory.delete(recursive: true);
    }
  });

  test('valores por defecto sin persistencia', () {
    final SettingsController controller = SettingsController();
    expect(controller.themeMode, ThemeMode.system);
    expect(controller.textSize, QbolaTextSize.normal);
    expect(controller.sendOnEnter, isTrue);
    expect(controller.messagePreview, isTrue);
    expect(controller.contactPolicy, ContactPolicy.contacts);
    expect(controller.readReceipts, isTrue);
    expect(controller.onlineVisibility, OnlineVisibility.contacts);
    expect(controller.mediaImages, isTrue);
    expect(controller.mediaVideos, isTrue);
    expect(controller.mediaAudio, isTrue);
    expect(controller.chatBackground, ChatBackground.none);
    expect(controller.chatBackgroundPath, isEmpty);
    expect(controller.isMuted('contact-1'), isFalse);
    // Relay cercano: apagado y cerrado por defecto (spec §7).
    expect(controller.nearbyRelayEnabled, isFalse);
    expect(controller.nearbyRelayAudience, RelayAudience.nobody);
    // Red local (C9.15): apagada por defecto.
    expect(controller.nearbyEnabled, isFalse);
  });

  test('persiste y recarga la red local (Nearby)', () async {
    final SettingsController first = SettingsController(store);
    await first.setNearbyEnabled(true);

    final SettingsController second = SettingsController(store);
    await second.load();
    expect(second.nearbyEnabled, isTrue);
  });

  test('persiste y recarga los ajustes de relay cercano', () async {
    final SettingsController first = SettingsController(store);
    await first.setNearbyRelayEnabled(true);
    await first.setNearbyRelayAudience(RelayAudience.contacts);

    final SettingsController second = SettingsController(store);
    await second.load();
    expect(second.nearbyRelayEnabled, isTrue);
    expect(second.nearbyRelayAudience, RelayAudience.contacts);
  });

  test('una audiencia desconocida en disco cae a nobody', () async {
    await store.writeValue(
      SettingsController.nearbyRelayAudienceKey,
      'valor-invalido',
    );
    final SettingsController controller = SettingsController(store);
    await controller.load();
    expect(controller.nearbyRelayAudience, RelayAudience.nobody);
  });

  test('persiste y recarga el modo de tema', () async {
    final SettingsController first = SettingsController(store);
    await first.setThemeMode(ThemeMode.dark);

    final SettingsController second = SettingsController(store);
    await second.load();
    expect(second.themeMode, ThemeMode.dark);
  });

  test('persiste y recarga el tamaño de texto', () async {
    final SettingsController first = SettingsController(store);
    await first.setTextSize(QbolaTextSize.large);

    final SettingsController second = SettingsController(store);
    await second.load();
    expect(second.textSize, QbolaTextSize.large);
  });

  test('persiste y recarga Enter para enviar', () async {
    final SettingsController first = SettingsController(store);
    await first.setSendOnEnter(false);

    final SettingsController second = SettingsController(store);
    await second.load();
    expect(second.sendOnEnter, isFalse);
  });

  test('persiste y recarga la previsualización de mensajes', () async {
    final SettingsController first = SettingsController(store);
    await first.setMessagePreview(false);

    final SettingsController second = SettingsController(store);
    await second.load();
    expect(second.messagePreview, isFalse);
  });

  test('persiste y recarga quién puede contactarme', () async {
    final SettingsController first = SettingsController(store);
    await first.setContactPolicy(ContactPolicy.nobody);

    final SettingsController second = SettingsController(store);
    await second.load();
    expect(second.contactPolicy, ContactPolicy.nobody);
  });

  test('persiste y recarga las confirmaciones de lectura', () async {
    final SettingsController first = SettingsController(store);
    await first.setReadReceipts(false);

    final SettingsController second = SettingsController(store);
    await second.load();
    expect(second.readReceipts, isFalse);
  });

  test('persiste y recarga quién ve tu estado en línea', () async {
    final SettingsController first = SettingsController(store);
    await first.setOnlineVisibility(OnlineVisibility.nobody);

    final SettingsController second = SettingsController(store);
    await second.load();
    expect(second.onlineVisibility, OnlineVisibility.nobody);
  });

  test('persiste y recarga los tipos de multimedia permitidos', () async {
    final SettingsController first = SettingsController(store);
    await first.setMediaImages(false);
    await first.setMediaVideos(false);

    final SettingsController second = SettingsController(store);
    await second.load();
    expect(second.mediaImages, isFalse);
    expect(second.mediaVideos, isFalse);
    expect(second.mediaAudio, isTrue);
  });

  test('persiste y recarga el fondo de chat', () async {
    final SettingsController first = SettingsController(store);
    await first.setChatBackground(ChatBackground.fondo2);
    await first.setChatBackgroundPath('/tmp/mi_foto.jpg');

    final SettingsController second = SettingsController(store);
    await second.load();
    expect(second.chatBackground, ChatBackground.fondo2);
    expect(second.chatBackgroundPath, '/tmp/mi_foto.jpg');
  });

  test('persiste y recarga los contactos silenciados', () async {
    final SettingsController first = SettingsController(store);
    await first.setMuted('contact-1', true);
    await first.setMuted('contact-2', true);
    await first.setMuted('contact-1', false);

    final SettingsController second = SettingsController(store);
    await second.load();
    expect(second.isMuted('contact-1'), isFalse);
    expect(second.isMuted('contact-2'), isTrue);
    expect(second.isMuted('contact-3'), isFalse);
  });

  test('load tolera un archivo corrupto', () async {
    await File(
      '${directory.path}/${SettingsStore.fileName}',
    ).writeAsString('{ no es json');

    final SettingsController controller = SettingsController(store);
    await controller.load();
    expect(controller.themeMode, ThemeMode.system);
    expect(controller.textSize, QbolaTextSize.normal);
    expect(controller.sendOnEnter, isTrue);
  });
}
