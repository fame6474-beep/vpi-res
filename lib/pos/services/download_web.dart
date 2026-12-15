// ignore: avoid_web_libraries_in_flutter, deprecated_member_use
import 'dart:html' as html;
import 'dart:math' as math;
import 'dart:typed_data';

void downloadBytes(Uint8List bytes, String filename,
    {String mimeType = 'application/pdf'}) {
  final blob = html.Blob([bytes], mimeType);
  final url = html.Url.createObjectUrlFromBlob(blob);
  final anchor = html.AnchorElement()
    ..href = url
    ..style.display = 'none'
    ..download = filename;
  html.document.body?.children.add(anchor);
  anchor.click();
  html.document.body?.children.remove(anchor);
  html.Url.revokeObjectUrl(url);
}

void printReceiptHtml(String htmlContent) {
  final printableHtml = htmlContent.replaceFirst(
    '</body>',
    '<div class="no-print" style="margin-top:14px;text-align:center;">'
        '<button onclick="window.print()" style="padding:10px 20px;font-size:14px;font-weight:bold;background:#C62828;color:#fff;border:none;border-radius:6px;cursor:pointer;">Print Now</button>'
        '</div>'
        '<style>@media print { .no-print { display: none !important; } }</style>'
        '<script>window.addEventListener("load",function(){setTimeout(function(){try{window.focus();window.print();}catch(_){}},120);});</script>'
        '</body>',
  );
  final blob = html.Blob([printableHtml], 'text/html');
  final url = html.Url.createObjectUrlFromBlob(blob);
  final iframe = html.IFrameElement()
    ..src = url
    ..style.position = 'fixed'
    ..style.right = '0'
    ..style.bottom = '0'
    ..style.width = '0'
    ..style.height = '0'
    ..style.border = '0';
  html.document.body?.append(iframe);
  Future.delayed(const Duration(seconds: 60), () {
    iframe.remove();
    html.Url.revokeObjectUrl(url);
  });
}

void openExternalUrl(String url) {
  html.window.open(url, '_blank');
}

/// Synthesizes a brief 2-tone kitchen bell chime without requiring external assets.
void playKdsChime() {
  try {
    const sampleRate = 8000;
    const samples = 2400; // 0.30s
    final data = ByteData(44 + samples);
    // RIFF header
    data.setUint32(0, 0x52494646, Endian.big); // RIFF
    data.setUint32(4, 36 + samples, Endian.little);
    data.setUint32(8, 0x57415645, Endian.big); // WAVE
    data.setUint32(12, 0x666d7420, Endian.big); // fmt
    data.setUint32(16, 16, Endian.little);
    data.setUint16(20, 1, Endian.little); // PCM
    data.setUint16(22, 1, Endian.little); // mono
    data.setUint32(24, sampleRate, Endian.little);
    data.setUint32(28, sampleRate, Endian.little);
    data.setUint16(32, 1, Endian.little);
    data.setUint16(34, 8, Endian.little); // 8-bit
    data.setUint32(36, 0x64617461, Endian.big); // data
    data.setUint32(40, samples, Endian.little);
    for (var i = 0; i < samples; i++) {
      final freq = i < 1000 ? 784.0 : 1046.5;
      final env = 1.0 - (i / samples);
      final v = (128 + (math.sin(2 * math.pi * freq * i / sampleRate) * 70 * env))
          .round()
          .clamp(0, 255);
      data.setUint8(44 + i, v);
    }
    final blob = html.Blob([data.buffer.asUint8List()], 'audio/wav');
    final url = html.Url.createObjectUrlFromBlob(blob);
    final audio = html.AudioElement(url);
    audio.play().catchError((_) {});
    Future.delayed(const Duration(seconds: 3), () => html.Url.revokeObjectUrl(url));
  } catch (_) {}
}
