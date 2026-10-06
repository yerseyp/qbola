import 'package:qbola/domain/models/enums.dart';

/// Estado de conectividad observado por el sistema.
///
/// No todo Wi-Fi implica Internet: [kind] describe el enlace y [hasInternet]
/// indica si realmente hay salida a Internet.
final class ConnectivityState {
  const ConnectivityState({
    required this.kind,
    this.hasInternet = false,
    this.isMetered = false,
  });

  final ConnectivityKind kind;
  final bool hasInternet;

  /// Conexión sujeta a consumo (por ejemplo, datos móviles).
  final bool isMetered;

  /// Sin conectividad de ningún tipo.
  static const ConnectivityState offline = ConnectivityState(
    kind: ConnectivityKind.none,
  );

  @override
  bool operator ==(Object other) =>
      other is ConnectivityState &&
      other.kind == kind &&
      other.hasInternet == hasInternet &&
      other.isMetered == isMetered;

  @override
  int get hashCode => Object.hash(kind, hasInternet, isMetered);

  @override
  String toString() =>
      'ConnectivityState(${kind.name}, internet: $hasInternet, metered: $isMetered)';
}
