import '../errors/app_error.dart';

/// Resultado de una operación: éxito ([Ok]) o error ([Err]).
///
/// El núcleo prefiere devolver [Result] en lugar de lanzar excepciones en
/// flujos esperables (por ejemplo, transporte no disponible).
sealed class Result<T> {
  const Result();

  /// Valor si la operación tuvo éxito; `null` en caso contrario.
  T? get valueOrNull;

  /// Error si la operación falló; `null` en caso contrario.
  AppError? get errorOrNull;

  /// `true` si la operación tuvo éxito.
  bool get isOk => this is Ok<T>;

  /// `true` si la operación falló.
  bool get isErr => this is Err<T>;
}

/// Resultado exitoso.
final class Ok<T> extends Result<T> {
  const Ok(this.value);

  final T value;

  @override
  T? get valueOrNull => value;

  @override
  AppError? get errorOrNull => null;
}

/// Resultado fallido.
final class Err<T> extends Result<T> {
  const Err(this.error);

  final AppError error;

  @override
  T? get valueOrNull => null;

  @override
  AppError? get errorOrNull => error;
}
