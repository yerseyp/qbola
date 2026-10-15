import 'package:qbola/infra/call/opus_sdp.dart';
import 'package:test/test.dart';

/// SDP mínimo con Opus, como el que genera libwebrtc para una llamada de voz.
const String _sdpWithOpus = 'v=0\r\n'
    'o=- 0 0 IN IP4 127.0.0.1\r\n'
    's=-\r\n'
    't=0 0\r\n'
    'm=audio 9 UDP/TLS/RTP/SAVPF 111\r\n'
    'c=IN IP4 0.0.0.0\r\n'
    'a=rtpmap:111 opus/48000/2\r\n'
    'a=fmtp:111 minptime=10;useinbandfec=1\r\n'
    'a=sendrecv\r\n';

void main() {
  test('ptime 0 → SDP intacto (comportamiento por defecto)', () {
    expect(applyOpusPtime(_sdpWithOpus, ptimeMs: 0), _sdpWithOpus);
  });

  test('SDP sin Opus → intacto', () {
    const String pcmu = 'v=0\r\n'
        'm=audio 9 UDP/TLS/RTP/SAVPF 0\r\n'
        'a=rtpmap:0 PCMU/8000\r\n';
    expect(applyOpusPtime(pcmu, ptimeMs: 40), pcmu);
  });

  test('añade ptime/maxptime al fmtp de Opus y las líneas de medios', () {
    final String out = applyOpusPtime(_sdpWithOpus, ptimeMs: 40, maxPtimeMs: 120);
    expect(out, contains('a=fmtp:111 minptime=10;useinbandfec=1;ptime=40;maxptime=120'));
    expect(out, contains('\r\na=ptime:40\r\n'));
    expect(out, contains('\r\na=maxptime:120\r\n'));
    // Las líneas `a=ptime` van **después** de `m=` (dentro de la sección de medios).
    final int mIndex = out.indexOf('m=audio');
    expect(mIndex, lessThan(out.indexOf('a=ptime:40')));
    // No se toca ninguna otra línea.
    expect(out, contains('a=rtpmap:111 opus/48000/2'));
    expect(out, contains('a=sendrecv'));
  });

  test('idempotente: aplicar dos veces no duplica ptime', () {
    final String once = applyOpusPtime(_sdpWithOpus, ptimeMs: 40);
    final String twice = applyOpusPtime(once, ptimeMs: 40);
    expect(twice, once);
    expect('ptime=40'.allMatches(twice).length, 1);
  });

  test('si falta el fmtp de Opus, lo crea tras el rtpmap', () {
    const String noFmtp = 'v=0\r\n'
        'm=audio 9 UDP/TLS/RTP/SAVPF 111\r\n'
        'a=rtpmap:111 opus/48000/2\r\n'
        'a=sendrecv\r\n';
    final String out = applyOpusPtime(noFmtp, ptimeMs: 40);
    expect(out, contains('a=fmtp:111 ptime=40;maxptime=120'));
    expect(out, contains('a=ptime:40'));
  });

  test('bitrate 0 → SDP intacto (sin tope)', () {
    expect(
      applyOpusBitrate(_sdpWithOpus, maxAverageBitrateBps: 0),
      _sdpWithOpus,
    );
  });

  test('bitrate: añade maxaveragebitrate preservando el resto del fmtp', () {
    final String out =
        applyOpusBitrate(_sdpWithOpus, maxAverageBitrateBps: 20000);
    expect(
      out,
      contains(
          'a=fmtp:111 minptime=10;useinbandfec=1;maxaveragebitrate=20000'),
    );
    // No toca codecs ni otras líneas.
    expect(out, contains('a=rtpmap:111 opus/48000/2'));
    expect(out, contains('a=sendrecv'));
  });

  test('bitrate: idempotente y reemplaza un valor previo', () {
    final String once =
        applyOpusBitrate(_sdpWithOpus, maxAverageBitrateBps: 20000);
    final String twice =
        applyOpusBitrate(once, maxAverageBitrateBps: 20000);
    expect(twice, once);
    final String lower = applyOpusBitrate(once, maxAverageBitrateBps: 16000);
    expect('maxaveragebitrate='.allMatches(lower).length, 1);
    expect(lower, contains('maxaveragebitrate=16000'));
  });

  test('bitrate sin Opus → intacto', () {
    const String pcmu = 'v=0\r\n'
        'm=audio 9 UDP/TLS/RTP/SAVPF 0\r\n'
        'a=rtpmap:0 PCMU/8000\r\n';
    expect(applyOpusBitrate(pcmu, maxAverageBitrateBps: 20000), pcmu);
  });

  test('combinado ptime + bitrate: ambos en el fmtp de Opus', () {
    String out = applyOpusPtime(_sdpWithOpus, ptimeMs: 40, maxPtimeMs: 120);
    out = applyOpusBitrate(out, maxAverageBitrateBps: 20000);
    expect(
      out,
      contains('a=fmtp:111 minptime=10;useinbandfec=1;ptime=40;maxptime=120;'
          'maxaveragebitrate=20000'),
    );
    expect(out, contains('\r\na=ptime:40\r\n'));
  });
}
