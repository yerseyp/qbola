// Ajustes del empaquetado y del bitrate de audio (Opus) **por SDP**.
//
// libwebrtc/flutter_webrtc **no exponen ninguna API** para el intervalo de
// paquetización (`ptime`) ni para el bitrate del encoder de Opus: no hay
// parámetro en `getUserMedia` ni en la configuración del par. La única vía es
// reescribir el SDP negociado. libwebrtc toma la configuración de **su emisor**
// del SDP **remoto**, así que hay que aplicarlo en offer **y** answer.
//
// `ptime` se fija a 40 ms: reduce a la mitad los paquetes y el overhead de
// framing por paquete, con un ahorro medido de ~25 % de datos por llamada a
// nivel UID (ver `docs/pe-rendimiento-datos.md` §5.4). Para volver al valor
// anterior: `--dart-define=QBOLA_OPUS_PTIME_MS=0`.
//
// El tope de bitrate (`maxaveragebitrate`) también se aplica **por defecto**
// (verificado en dispositivo: libwebrtc lo honra). Con el valor 0 no se toca.

/// `ptime` (ms) que se intentará negociar. `0` = desactivado.
/// Por defecto **40 ms** (≈25 pps en vez de ≈50).
const int kOpusPtimeMs = int.fromEnvironment(
  'QBOLA_OPUS_PTIME_MS',
  defaultValue: 40,
);

/// `maxptime` (ms) anunciado. Solo se usa si [kOpusPtimeMs] > 0.
const int kOpusMaxPtimeMs = int.fromEnvironment(
  'QBOLA_OPUS_MAXPTIME_MS',
  defaultValue: 120,
);

/// Tope de bitrate medio de Opus (bps) que se anuncia en el `fmtp`.
///
/// Por defecto **20000 bps** (20 kbps): verificado en dispositivo que libwebrtc
/// lo respeta (media ≈−44 %, datos de la llamada ≈−25 %) y con calidad
/// aceptable. Para **quitar** el tope:
/// `--dart-define=QBOLA_OPUS_MAXAVG_BITRATE=0`.
const int kOpusMaxAverageBitrateBps = int.fromEnvironment(
  'QBOLA_OPUS_MAXAVG_BITRATE',
  defaultValue: 20000,
);

/// Reescribe `ptime`/`maxptime` de **Opus** en [sdp].
///
/// - Localiza el códec Opus por su `a=rtpmap:<pt> opus/...`.
/// - Añade o reemplaza `ptime=<ptimeMs>` y `maxptime=<maxPtimeMs>` en la línea
///   `a=fmtp:<pt>` (la crea si no existía) y añade `a=ptime` / `a=maxptime`
///   **dentro** de la sección de medios (junto al `fmtp`, nunca antes de `m=`).
///
/// Es un cambio **quirúrgico**: no toca codecs, fingerprint, ICE ni ninguna otra
/// línea. Si [ptimeMs] <= 0 o no hay Opus, devuelve [sdp] **sin cambios**.
String applyOpusPtime(
  String sdp, {
  required int ptimeMs,
  int maxPtimeMs = 120,
}) {
  if (ptimeMs <= 0) {
    return sdp;
  }
  return _applyOpusFmtp(
    sdp,
    params: <String, String>{
      'ptime': '$ptimeMs',
      'maxptime': '$maxPtimeMs',
    },
    dropMediaPrefixes: const <String>['a=ptime:', 'a=maxptime:'],
    mediaLines: <String>['a=ptime:$ptimeMs', 'a=maxptime:$maxPtimeMs'],
  );
}

/// Fija `maxaveragebitrate` en el `fmtp` de **Opus** de [sdp].
///
/// Igual que [applyOpusPtime], es quirúrgico e idempotente. Si
/// [maxAverageBitrateBps] <= 0 o no hay Opus, devuelve [sdp] **sin cambios**.
String applyOpusBitrate(String sdp, {required int maxAverageBitrateBps}) {
  if (maxAverageBitrateBps <= 0) {
    return sdp;
  }
  return _applyOpusFmtp(
    sdp,
    params: <String, String>{
      'maxaveragebitrate': '$maxAverageBitrateBps',
    },
  );
}

/// Reescribe los parámetros [params] del `fmtp` de Opus y, si [mediaLines] no
/// está vacío, inserta esas líneas justo detrás del `fmtp`.
///
/// Descarta las claves de [params] ya presentes (y las líneas de medios que
/// empiecen por algún prefijo de [dropMediaPrefixes]) para ser **idempotente**.
/// Sin Opus en el SDP, devuelve [sdp] sin cambios.
String _applyOpusFmtp(
  String sdp, {
  required Map<String, String> params,
  List<String> dropMediaPrefixes = const <String>[],
  List<String> mediaLines = const <String>[],
}) {
  final String eol = sdp.contains('\r\n') ? '\r\n' : '\n';
  final List<String> lines = sdp.split(RegExp(r'\r\n|\n|\r'));

  // Tipo de payload de Opus (primera coincidencia: la app es solo audio).
  final RegExp rtpmap = RegExp(r'^a=rtpmap:(\d+)\s+opus/', caseSensitive: false);
  int? opusPt;
  for (final String line in lines) {
    final RegExpMatch? m = rtpmap.firstMatch(line);
    if (m != null) {
      opusPt = int.tryParse(m.group(1)!);
      break;
    }
  }
  if (opusPt == null) {
    return sdp;
  }

  final String prefix = 'a=fmtp:$opusPt';
  final RegExp rtpmapForPt = RegExp('^a=rtpmap:$opusPt\\s', caseSensitive: false);
  final int fmtpIndex = lines.indexWhere((String l) => _isOpusFmtp(l, prefix));
  final int rtpmapIndex = lines.indexWhere(rtpmapForPt.hasMatch);
  final int anchor = fmtpIndex >= 0 ? fmtpIndex : rtpmapIndex;
  if (anchor < 0) {
    return sdp;
  }

  final List<String> out = <String>[];
  for (int i = 0; i < lines.length; i++) {
    if (i != anchor) {
      final String l = lines[i];
      if (dropMediaPrefixes.any(l.startsWith)) {
        continue;
      }
      out.add(l);
      continue;
    }
    if (fmtpIndex >= 0) {
      final String existing = lines[i].length > prefix.length
          ? lines[i].substring(prefix.length + 1)
          : '';
      out.add('$prefix ${_mergeParams(existing, params)}');
    } else {
      out.add(lines[i]);
      out.add('$prefix ${_mergeParams('', params)}');
    }
    out.addAll(mediaLines);
  }
  return out.join(eol);
}

/// `true` si [line] es la línea `a=fmtp:<pt>` del códec (y no de otro pt).
bool _isOpusFmtp(String line, String prefix) =>
    line.startsWith(prefix) &&
    (line.length == prefix.length || line[prefix.length] == ' ');

/// Sustituye (o añade) [set] en la lista `k=v;…` de un `fmtp`, preservando el
/// resto y el orden. Las claves de [set] se descartan antes de re-añadirlas.
String _mergeParams(String base, Map<String, String> set) {
  final Set<String> keys = set.keys.toSet();
  final List<String> kept = base
      .split(';')
      .where((String p) => p.isNotEmpty)
      .where((String p) => !keys.any((String k) => p.startsWith('$k=')))
      .toList();
  for (final MapEntry<String, String> entry in set.entries) {
    kept.add('${entry.key}=${entry.value}');
  }
  return kept.join(';');
}
