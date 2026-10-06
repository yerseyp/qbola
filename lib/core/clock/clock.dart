/// Abstracción de tiempo del núcleo.
///
/// El dominio nunca debe llamar a `DateTime.now()` directamente: toda noción
/// de "ahora" pasa por [Clock], lo que permite tests deterministas.
abstract class Clock {
  /// Devuelve el instante actual según esta fuente de tiempo.
  DateTime now();
}

/// Implementación real basada en el reloj del sistema.
final class SystemClock implements Clock {
  const SystemClock();

  @override
  DateTime now() => DateTime.now();
}

/// Reloj controlado manualmente para tests deterministas.
final class FakeClock implements Clock {
  FakeClock(this._now);

  DateTime _now;

  @override
  DateTime now() => _now;

  /// Avanza el reloj la duración indicada.
  void advance(Duration duration) {
    _now = _now.add(duration);
  }

  /// Fija el reloj en un instante concreto.
  void set(DateTime instant) {
    _now = instant;
  }
}
