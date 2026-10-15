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
    this.relayChargingOnly = false,
    this.relayMinBatteryPercent = 0,
    this.relayStartHour,
    this.relayEndHour,
  }) : assert(dailyBudgetBytes >= 0, 'dailyBudgetBytes no puede ser negativo'),
       assert(usedTodayBytes >= 0, 'usedTodayBytes no puede ser negativo'),
       assert(
         relayMinBatteryPercent >= 0 && relayMinBatteryPercent <= 100,
         'relayMinBatteryPercent debe estar entre 0 y 100',
       ),
       assert(
         relayStartHour == null || (relayStartHour >= 0 && relayStartHour <= 23),
         'relayStartHour debe estar entre 0 y 23',
       ),
       assert(
         relayEndHour == null || (relayEndHour >= 0 && relayEndHour <= 23),
         'relayEndHour debe estar entre 0 y 23',
       );

  final int dailyBudgetBytes;
  final int usedTodayBytes;
  final bool allowMobileData;

  /// Si el dispositivo puede actuar como relay (spec §7).
  final bool relayEnabled;

  /// Solo hacer de relay mientras el dispositivo está cargando (spec §8).
  final bool relayChargingOnly;

  /// Batería mínima (%) para hacer de relay; `0` = sin umbral (spec §8).
  final int relayMinBatteryPercent;

  /// Hora inicial de la ventana permitida para el relay (0..23); `null` = sin
  /// restricción horaria. Si es mayor que [relayEndHour], la ventana cruza
  /// medianoche (spec §8).
  final int? relayStartHour;

  /// Hora final (exclusiva) de la ventana permitida para el relay (0..23).
  final int? relayEndHour;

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
      other.relayEnabled == relayEnabled &&
      other.relayChargingOnly == relayChargingOnly &&
      other.relayMinBatteryPercent == relayMinBatteryPercent &&
      other.relayStartHour == relayStartHour &&
      other.relayEndHour == relayEndHour;

  @override
  int get hashCode => Object.hash(
    dailyBudgetBytes,
    usedTodayBytes,
    allowMobileData,
    relayEnabled,
    relayChargingOnly,
    relayMinBatteryPercent,
    relayStartHour,
    relayEndHour,
  );

  @override
  String toString() =>
      'DataPolicy($usedTodayBytes/$dailyBudgetBytes bytes, móvil: $allowMobileData)';
}
