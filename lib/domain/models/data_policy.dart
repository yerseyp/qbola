/// Política de datos del usuario.
///
/// `DataPolicyEngine` decidirá con esta política si una transmisión se envía,
/// espera o se bloquea. P0 solo define el modelo.
final class DataPolicy {
  DataPolicy({
    required this.dailyBudgetBytes,
    this.usedTodayBytes = 0,
    this.allowMobileData = true,
    this.relayEnabled = true,
  }) : assert(dailyBudgetBytes >= 0, 'dailyBudgetBytes no puede ser negativo'),
       assert(usedTodayBytes >= 0, 'usedTodayBytes no puede ser negativo');

  final int dailyBudgetBytes;
  final int usedTodayBytes;
  final bool allowMobileData;
  final bool relayEnabled;

  /// Presupuesto restante (nunca negativo).
  int get remainingBytes {
    final remaining = dailyBudgetBytes - usedTodayBytes;
    return remaining < 0 ? 0 : remaining;
  }

  @override
  bool operator ==(Object other) =>
      other is DataPolicy &&
      other.dailyBudgetBytes == dailyBudgetBytes &&
      other.usedTodayBytes == usedTodayBytes &&
      other.allowMobileData == allowMobileData &&
      other.relayEnabled == relayEnabled;

  @override
  int get hashCode => Object.hash(
    dailyBudgetBytes,
    usedTodayBytes,
    allowMobileData,
    relayEnabled,
  );

  @override
  String toString() =>
      'DataPolicy($usedTodayBytes/$dailyBudgetBytes bytes, móvil: $allowMobileData)';
}
