import 'package:qbola/domain/models/enums.dart';
import 'package:qbola/domain/models/identifiers.dart';
import 'package:qbola/domain/models/value_types.dart';

/// Contacto: relación entre la identidad local y otra identidad.
final class Contact {
  Contact({
    required this.id,
    required this.alias,
    required this.signingKey,
    required this.exchangeKey,
    required this.fingerprint,
    required this.status,
    required this.source,
    required this.addedAt,
    this.verifiedAt,
  });

  final ContactId id;
  final Alias alias;
  final PublicSigningKey signingKey;
  final PublicExchangeKey exchangeKey;
  final Fingerprint fingerprint;
  final ContactStatus status;
  final ContactSource source;
  final DateTime addedAt;

  /// Momento en que se verificó criptográficamente la identidad del contacto.
  final DateTime? verifiedAt;

  bool get isVerified => verifiedAt != null;

  Contact copyWith({
    Alias? alias,
    ContactStatus? status,
    DateTime? verifiedAt,
    bool clearVerifiedAt = false,
  }) => Contact(
    id: id,
    alias: alias ?? this.alias,
    signingKey: signingKey,
    exchangeKey: exchangeKey,
    fingerprint: fingerprint,
    status: status ?? this.status,
    source: source,
    addedAt: addedAt,
    verifiedAt: clearVerifiedAt ? null : (verifiedAt ?? this.verifiedAt),
  );

  @override
  bool operator ==(Object other) =>
      other is Contact &&
      other.id == id &&
      other.alias == alias &&
      other.signingKey == signingKey &&
      other.exchangeKey == exchangeKey &&
      other.fingerprint == fingerprint &&
      other.status == status &&
      other.source == source &&
      other.addedAt == addedAt &&
      other.verifiedAt == verifiedAt;

  @override
  int get hashCode => Object.hash(
    id,
    alias,
    signingKey,
    exchangeKey,
    fingerprint,
    status,
    source,
    addedAt,
    verifiedAt,
  );

  @override
  String toString() => 'Contact($id, ${alias.value}, $status)';
}
