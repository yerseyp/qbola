// Los parámetros de inyección usan nombres públicos y los campos se mantienen
// privados; el lint `prefer_initializing_formals` no aplica.
// ignore_for_file: prefer_initializing_formals
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:qbola/core/clock/clock.dart';

/// Vigencia de una entrada de la caché `@username → tarjeta`.
///
/// Corta a propósito: un nombre puede **liberarse y reasignarse** a otra
/// identidad (cooldown de 90 días en el servidor), así que una entrada vieja
/// nunca debe sobrevivir mucho tiempo.
const Duration kUsernameCacheTtl = Duration(hours: 24);

/// Entrada cacheada: bytes de la `IdentityCard` (sin verificar todavía).
final class UsernameCacheEntry {
  const UsernameCacheEntry({required this.cardBytes, required this.resolvedAt});

  final Uint8List cardBytes;
  final DateTime resolvedAt;
}

/// Caché local `@username → tarjeta` (ahorro de datos).
///
/// Guarda los **bytes** de la tarjeta sin interpretarlos: quien la use debe
/// decodificarla y **verificar la firma** (una caché manipulada no puede
/// fabricar identidades).
///
/// No se cachean resultados negativos: si alguien activa su descubribilidad, el
/// siguiente intento debe encontrarlo.
///
/// El archivo no se cifra (la tarjeta es información pública); las escrituras se
/// serializan para no corromperlo.
final class UsernameCache {
  UsernameCache({
    required Directory directory,
    this.ttl = kUsernameCacheTtl,
    Clock clock = const SystemClock(),
  }) : _directory = directory,
       _clock = clock;

  /// Nombre del archivo dentro del directorio de datos (DTO-12).
  static const String fileName = 'username_cache.json';

  final Directory _directory;
  final Duration ttl;
  final Clock _clock;

  final Map<String, UsernameCacheEntry> _entries =
      <String, UsernameCacheEntry>{};

  Future<void> _lastWrite = Future<void>.value();

  bool _loaded = false;
  Future<void>? _loading;

  File get _file => File('${_directory.path}/$fileName');

  /// Cuántas entradas vigentes hay en memoria.
  int get length => _entries.length;

  /// Carga el archivo **una sola vez** (idempotente y seguro de llamar en cada uso).
  Future<void> ensureLoaded() {
    if (_loaded) {
      return Future<void>.value();
    }
    return _loading ??= load();
  }

  /// Carga el archivo (una vez). Un archivo ausente o corrupto deja la caché vacía.
  Future<void> load() async {
    final File file = _file;
    _entries.clear();
    if (!await file.exists()) {
      _loaded = true;
      _loading = null;
      return;
    }
    try {
      final Object? decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map) {
        return;
      }
      final DateTime now = _clock.now();
      decoded.forEach((Object? key, Object? value) {
        if (key is! String || value is! Map) {
          return;
        }
        final Object? cardHex = value['card'];
        final Object? atMs = value['at'];
        if (cardHex is! String || atMs is! int) {
          return;
        }
        final DateTime resolvedAt = DateTime.fromMillisecondsSinceEpoch(
          atMs,
          isUtc: true,
        );
        if (now.toUtc().difference(resolvedAt) > ttl) {
          return; // expirada: se descarta al cargar
        }
        try {
          _entries[key] = UsernameCacheEntry(
            cardBytes: _bytesFromHex(cardHex),
            resolvedAt: resolvedAt,
          );
        } on FormatException {
          // Entrada corrupta: se ignora.
        }
      });
    } on FormatException {
      _entries.clear();
    } on FileSystemException {
      _entries.clear();
    } finally {
      _loaded = true;
      _loading = null;
    }
  }

  /// Entrada vigente para [normalized], o `null` si falta o expiró.
  UsernameCacheEntry? get(String normalized) {
    final UsernameCacheEntry? entry = _entries[normalized];
    if (entry == null) {
      return null;
    }
    if (_clock.now().toUtc().difference(entry.resolvedAt) > ttl) {
      _entries.remove(normalized);
      unawaitedFlush();
      return null;
    }
    return entry;
  }

  /// Guarda (o refresca) la tarjeta de [normalized].
  Future<void> put(String normalized, Uint8List cardBytes) {
    _entries[normalized] = UsernameCacheEntry(
      cardBytes: Uint8List.fromList(cardBytes),
      resolvedAt: _clock.now().toUtc(),
    );
    return _flush();
  }

  /// Invalida una entrada (p. ej. al bloquear a ese contacto).
  Future<void> remove(String normalized) {
    if (_entries.remove(normalized) == null) {
      return Future<void>.value();
    }
    return _flush();
  }

  /// Vacía la caché por completo.
  Future<void> clear() {
    _entries.clear();
    return _flush();
  }

  /// Descarta lo expirado y persiste.
  Future<void> prune() {
    final DateTime now = _clock.now().toUtc();
    _entries.removeWhere(
      (String _, UsernameCacheEntry entry) =>
          now.difference(entry.resolvedAt) > ttl,
    );
    return _flush();
  }

  void unawaitedFlush() {
    _lastWrite = _lastWrite.then((_) => _write());
  }

  Future<void> _flush() {
    _lastWrite = _lastWrite.then((_) => _write());
    return _lastWrite;
  }

  Future<void> _write() async {
    try {
      await _directory.create(recursive: true);
      final Map<String, Object?> data = <String, Object?>{
        for (final MapEntry<String, UsernameCacheEntry> e in _entries.entries)
          e.key: <String, Object?>{
            'card': _hex(e.value.cardBytes),
            'at': e.value.resolvedAt.millisecondsSinceEpoch,
          },
      };
      final File tmp = File('${_file.path}.tmp');
      await tmp.writeAsString(jsonEncode(data), flush: true);
      await tmp.rename(_file.path);
    } on Object {
      // Es una caché: un fallo de escritura no debe romper la app.
    }
  }

  static String _hex(List<int> bytes) =>
      bytes.map((int b) => b.toRadixString(16).padLeft(2, '0')).join();

  static Uint8List _bytesFromHex(String hex) {
    final String clean = hex.startsWith(r'\x') ? hex.substring(2) : hex;
    if (clean.length.isOdd) {
      throw const FormatException('hex de longitud impar');
    }
    final Uint8List out = Uint8List(clean.length ~/ 2);
    for (int i = 0; i < out.length; i++) {
      out[i] = int.parse(clean.substring(i * 2, i * 2 + 2), radix: 16);
    }
    return out;
  }
}
