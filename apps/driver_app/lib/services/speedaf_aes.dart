import 'dart:convert';
import 'dart:typed_data';
import 'package:pointycastle/export.dart';

/// AES-128-CBC ZeroPadding implementation matching SpeedAF official cryptographic specification.
class SpeedafAes {
  static const String keyStr = 'f351ddc7e3698ab8';
  static const String ivStr = '02f3b743271aef51';

  /// Encrypts plaintext using AES-128-CBC ZeroPadding and returns base64 ciphertext.
  static String encrypt(String plaintext, {String key = keyStr, String iv = ivStr}) {
    final keyBytes = Uint8List.fromList(utf8.encode(key));
    final ivBytes = Uint8List.fromList(utf8.encode(iv));
    final plainBytes = utf8.encode(plaintext);

    final padLen = (16 - (plainBytes.length % 16)) % 16;
    final padded = Uint8List(plainBytes.length + padLen);
    padded.setRange(0, plainBytes.length, plainBytes);

    final cbc = CBCBlockCipher(AESEngine());
    final params = ParametersWithIV<KeyParameter>(KeyParameter(keyBytes), ivBytes);
    cbc.init(true, params);

    final out = Uint8List(padded.length);
    for (int offset = 0; offset < padded.length; offset += 16) {
      cbc.processBlock(padded, offset, out, offset);
    }
    return base64.encode(out);
  }
}
