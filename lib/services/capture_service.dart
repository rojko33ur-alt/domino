import 'dart:typed_data';

import 'package:flutter/services.dart';

class CaptureService {
  static const MethodChannel _channel = MethodChannel('domino_coach/capture');

  Future<bool> start() async {
    try {
      return await _channel.invokeMethod<bool>('startCapture') ?? false;
    } on PlatformException catch (error) {
      throw CaptureException(error.message ?? 'تعذر بدء التقاط الشاشة.');
    } on MissingPluginException {
      throw const CaptureException('ميزة التقاط الشاشة غير مدعومة في هذا البناء.');
    }
  }

  Future<void> requestOverlay() async {
    await _channel.invokeMethod<void>('requestOverlay');
  }

  Future<Uint8List> capture({bool immediate = false}) async {
    try {
      final bytes = await _channel.invokeMethod<Uint8List>(
        immediate ? 'captureNow' : 'capture',
      );
      if (bytes == null || bytes.isEmpty) {
        throw const CaptureException('لم يتم الحصول على لقطة من الشاشة.');
      }
      return bytes;
    } on PlatformException catch (error) {
      throw CaptureException(error.message ?? 'تعذر التقاط الشاشة.');
    } on MissingPluginException {
      throw const CaptureException('ميزة التقاط الشاشة غير مدعومة في هذا البناء.');
    }
  }

  Future<void> showAdvice(String text) async {
    await _channel.invokeMethod<void>('showAdvice', text);
  }

  Future<void> logAnalysis(String text) async {
    await _channel.invokeMethod<void>('logAnalysis', text);
  }

  Future<void> logTest(bool success, [String error = '']) async {
    await _channel.invokeMethod<void>('logTest', {
      'success': success,
      'error': error,
    });
  }

  Future<void> stop() async {
    try {
      await _channel.invokeMethod<bool>('stopCapture');
    } catch (_) {
      // لا حاجة لإيقاف خدمة انتهت بالفعل.
    }
  }

  static Future<Uint8List> compress(
    Uint8List bytes, {
    int maxWidth = 1280,
    int quality = 85,
  }) async {
    return bytes;
  }
}

class CaptureException implements Exception {
  final String message;

  const CaptureException(this.message);

  @override
  String toString() => message;
}
