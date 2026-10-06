import 'package:qbola/domain/models/identity.dart';
import 'package:qbola/domain/models/value_types.dart';

/// Servicio de identidad.
///
/// Esqueleto de contrato: la implementación llegará en P1. Depende solo de
/// puertos (no de infraestructura concreta).
abstract class IdentityService {
  /// Crea una identidad nueva generando su clave y su alias.
  Future<Identity> createIdentity({required Alias alias});

  /// Devuelve la identidad local, o `null` si aún no existe.
  Future<Identity?> currentIdentity();

  /// Construye la tarjeta de identidad compartible (QR/código).
  Future<IdentityCard> buildIdentityCard();
}
