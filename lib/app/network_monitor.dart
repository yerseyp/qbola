import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:qbola/infra/transport/supabase_relay_client.dart'
    show kQbolaSupabaseAnonKey, kQbolaSupabaseUrl;

/// Calidad de la conexión estimada a partir de la latencia medida al relay.
enum ConnectionQuality {
  excellent('Excelente'),
  good('Buena'),
  weak('Débil'),
  offline('Sin conexión');

  const ConnectionQuality(this.label);

  /// Etiqueta visible al usuario.
  final String label;
}

/// Qué se puede hacer con la conexión actual.
///
/// Cuanto más interactivo el medio, más sensible es al retardo: una videollamada
/// necesita mucho menos retardo que un mensaje de texto.
enum NetworkCapability {
  video('Vídeo'),
  call('Llamada'),
  audio('Audio'),
  text('Texto');

  const NetworkCapability(this.label);

  /// Etiqueta visible al usuario.
  final String label;
}

/// Veredicto de una [NetworkCapability] con la conexión actual.
enum CapabilityStatus {
  /// Se puede usar sin problemas.
  good,

  /// Funciona, pero justo: puede cortarse o tener retardo.
  limited,

  /// No se recomienda (o no hay conexión).
  poor,
}

/// Monitor de red de Qbolá: **latencia** al relay y **tráfico** (bytes).
///
/// - **Latencia**: sondea periódicamente el backend (Supabase) y mide el
///   ida/vuelta real; es la "velocidad de conexión" que ve el usuario.
/// - **Tráfico**: acumula los bytes de los sobres cifrados depositados y
///   recibidos del relay, en total y por contacto (su conversación).
///
/// Es un [ChangeNotifier]: la UI que lo escucha se reconstruye con cada
/// medición o mensaje. Se crea una vez (en la raíz de la app) y vive con ella.
class NetworkMonitor extends ChangeNotifier {
  NetworkMonitor({this.probeInterval = const Duration(seconds: 15)});

  /// Frecuencia del sondeo de latencia.
  final Duration probeInterval;

  static const Duration _probeTimeout = Duration(seconds: 5);

  final HttpClient _client = HttpClient();
  Timer? _timer;
  bool _probing = false;
  bool _disposed = false;

  int _sentBytes = 0;
  int _receivedBytes = 0;
  final Map<String, int> _byContact = <String, int>{};
  Duration? _latency;

  /// Bytes enviados al relay.
  int get sentBytes => _sentBytes;

  /// Bytes recibidos del relay.
  int get receivedBytes => _receivedBytes;

  /// Total de bytes intercambiados con el relay (todos los chats).
  int get totalBytes => _sentBytes + _receivedBytes;

  /// Latencia medida al backend, o `null` si no hubo respuesta.
  Duration? get latency => _latency;

  /// Si el sondeo está en marcha (la app ya entró al shell).
  ///
  /// Fuera de ahí (onboarding, bloqueo) no tiene sentido mostrar el indicador:
  /// marcaría "Sin conexión" sin haber medido nada.
  bool get isActive => _timer != null;

  /// Bytes intercambiados con [contactId] (ida y vuelta).
  int bytesFor(String contactId) => _byContact[contactId] ?? 0;

  /// Calidad derivada de [latency].
  ConnectionQuality get quality {
    final Duration? latency = _latency;
    if (latency == null) {
      return ConnectionQuality.offline;
    }
    final int milliseconds = latency.inMilliseconds;
    if (milliseconds < 150) {
      return ConnectionQuality.excellent;
    }
    if (milliseconds < 400) {
      return ConnectionQuality.good;
    }
    return ConnectionQuality.weak;
  }

  /// Veredicto de [capability] con la latencia medida.
  ///
  /// Es **orientativo**: se deriva del retardo, no de una prueba real de cada
  /// medio. `excellent` da todo por bueno; `good` deja el vídeo justo; `weak`
  /// solo aguanta el texto; `offline` no aguanta nada.
  CapabilityStatus statusFor(NetworkCapability capability) {
    switch (quality) {
      case ConnectionQuality.excellent:
        return CapabilityStatus.good;
      case ConnectionQuality.good:
        return capability == NetworkCapability.video
            ? CapabilityStatus.limited
            : CapabilityStatus.good;
      case ConnectionQuality.weak:
        return capability == NetworkCapability.text
            ? CapabilityStatus.limited
            : CapabilityStatus.poor;
      case ConnectionQuality.offline:
        return CapabilityStatus.poor;
    }
  }

  /// Si la conexión da para **todo** (todos los veredictos en verde).
  bool get supportsEverything => NetworkCapability.values.every(
    (NetworkCapability capability) =>
        statusFor(capability) == CapabilityStatus.good,
  );

  /// Registra el tráfico de un sobre.
  ///
  /// [contactId] es `null` cuando no se pudo atribuir a un contacto; [outgoing]
  /// distingue lo enviado de lo recibido.
  void recordTraffic(int bytes, {String? contactId, required bool outgoing}) {
    if (bytes <= 0) {
      return;
    }
    if (outgoing) {
      _sentBytes += bytes;
    } else {
      _receivedBytes += bytes;
    }
    if (contactId != null && contactId.isNotEmpty) {
      _byContact[contactId] = (_byContact[contactId] ?? 0) + bytes;
    }
    _notify();
  }

  /// Empieza el sondeo periódico de latencia.
  void start() {
    if (_timer != null) {
      return;
    }
    unawaited(probe());
    _timer = Timer.periodic(probeInterval, (_) => unawaited(probe()));
    _notify();
  }

  /// Detiene el sondeo (sin liberar el cliente HTTP).
  void stop() {
    _timer?.cancel();
    _timer = null;
    _notify();
  }

  /// Mide el ida/vuelta al backend.
  ///
  /// Silencioso ante fallos: deja [latency] en `null` (sin conexión). Cualquier
  /// respuesta HTTP —aunque sea de error— cuenta como ida/vuelta válida, porque
  /// lo que se mide es el tiempo de red, no el resultado.
  Future<void> probe() async {
    if (_probing) {
      return;
    }
    _probing = true;
    final Stopwatch watch = Stopwatch()..start();
    try {
      final HttpClientRequest request = await _client
          .getUrl(Uri.parse('$kQbolaSupabaseUrl/auth/v1/health'))
          .timeout(_probeTimeout);
      request.headers.set('apikey', kQbolaSupabaseAnonKey);
      final HttpClientResponse response = await request.close().timeout(
        _probeTimeout,
      );
      watch.stop();
      _latency = watch.elapsed;
      await response.drain<void>();
    } on Object {
      _latency = null;
    } finally {
      _probing = false;
      _notify();
    }
  }

  void _notify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    stop();
    _client.close(force: true);
    super.dispose();
  }
}

/// Expone el [NetworkMonitor] a todo el árbol de widgets.
///
/// Al ser un [InheritedNotifier], los widgets que llaman a [of] se reconstruyen
/// cuando cambian las métricas. Se monta **sobre** el `MaterialApp` para que
/// también lo vean las rutas empujadas encima del shell.
class NetworkScope extends InheritedNotifier<NetworkMonitor> {
  const NetworkScope({
    super.key,
    required NetworkMonitor monitor,
    required super.child,
  }) : super(notifier: monitor);

  /// Devuelve el monitor y registra la dependencia.
  static NetworkMonitor of(BuildContext context) {
    final NetworkScope? scope = context
        .dependOnInheritedWidgetOfExactType<NetworkScope>();
    assert(scope != null, 'No se encontró NetworkScope en el árbol.');
    return scope!.notifier!;
  }
}
