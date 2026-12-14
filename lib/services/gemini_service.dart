import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

class GeminiException implements Exception {
  final String message;

  const GeminiException(this.message);

  @override
  String toString() => message;
}

class GeminiService {
  static const String defaultModel = 'gemini-2.5-flash';

  static const String _systemPrompt = '''
أنت خبير محترف في لعبة الدومينو (بلاطة من 0 إلى 6 لكل طرف).
مهمتك: قراءة صورة ملعب لعبة دومينو من الهاتف، أو قراءة حالة يدوية يرسلها المستخدم،
ثم تحديد أفضل حركة للاعب الحالي وفق قواعد الدومينو وأفضل الاستراتيجيات.

أعد JSON صالحًا فقط (بدون أي نص إضافي ولا علامات markdown) بهذه البنية:
{
  "left_end": number|null,
  "right_end": number|null,
  "my_hand": [{"a": 0, "b": 0}],
  "required_tile": {"a": 0, "b": 0}|null,
  "recommendation": {
    "tile": {"a": 0, "b": 0},
    "position": "left|right",
    "reason": "سبب مختصر بالعربية"
  },
  "alternatives": [
    {"tile": {"a": 0, "b": 0}, "position": "left|right", "reason": "سبب مختصر"}
  ],
  "confidence": 0.0
}

قواعد إلزامية:
- كل قيمة بين 0 و6، وكل بلاطة تصف قيمتين (a و b).
- hand يجب أن تحتوي البلاطات الظاهرة في يد اللاعب فقط.
- position هي "left" أو "right" حسب طرف الطاولة المفتوح الذي يوضع عنده البلاطة.
- إذا لم تكن الصورة واضحة أو كانت البيانات ناقصة، املأ الحقول بما تراه مع خفض confidence، ولا تخترع بيانات.
''';

  Future<Map<String, dynamic>> analyzeImage({
    required Uint8List imageBytes,
    required String apiKey,
    String model = defaultModel,
  }) {
    return _generate(
      apiKey: apiKey,
      model: model,
      parts: [
        {'text': '$_systemPrompt\n\nحلّل هذه الصورة وأعد JSON.'},
        {
          'inline_data': {
            'mime_type': 'image/jpeg',
            'data': base64Encode(imageBytes),
          }
        },
      ],
    );
  }

  Future<Map<String, dynamic>> analyzeState({
    required Map<String, dynamic> state,
    required String apiKey,
    String model = defaultModel,
  }) {
    return _generate(
      apiKey: apiKey,
      model: model,
      parts: [
        {'text': '$_systemPrompt\n\nحالة اللعبة اليدوية:\n${jsonEncode(state)}\n\nأعد JSON.'},
      ],
    );
  }

  Future<void> testKey({
    required String apiKey,
    String model = defaultModel,
  }) async {
    final key = apiKey.trim();
    if (key.isEmpty) {
      throw const GeminiException('أدخل مفتاح Gemini أولًا.');
    }
    final uri = Uri.parse(
      'https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent?key=$key',
    );
    print('Testing Gemini API key...');
    try {
      final response = await http.post(
        uri,
        headers: const {'Content-Type': 'application/json'},
        body: jsonEncode({
          'contents': [
            {
              'role': 'user',
              'parts': [
                {'text': 'مرحباً'}
              ]
            }
          ],
          'generationConfig': {'maxOutputTokens': 8},
        }),
      ).timeout(const Duration(seconds: 30));
      if (response.statusCode != 200) {
        throw GeminiException(_friendlyError(response.statusCode, response.body));
      }
    } on SocketException {
      throw const GeminiException('لا يوجد اتصال بالإنترنت.');
    } on HttpException {
      throw const GeminiException('تعذر الاتصال بخادم Gemini.');
    } on GeminiException {
      rethrow;
    } catch (error) {
      throw GeminiException('فشل فحص المفتاح: $error');
    }
  }

  Future<Map<String, dynamic>> _generate({
    required String apiKey,
    required String model,
    required List<Map<String, dynamic>> parts,
  }) async {
    final key = apiKey.trim();
    if (key.isEmpty) {
      throw const GeminiException('أضف مفتاح Gemini من الإعدادات أولًا.');
    }

    final uri = Uri.parse(
      'https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent?key=$key',
    );

    http.Response response;
    print('Sending to Gemini...');
    try {
      response = await http
          .post(
            uri,
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({
              'contents': [
                {'role': 'user', 'parts': parts}
              ],
              'generationConfig': {
                'temperature': 0.2,
                'responseMimeType': 'application/json',
              },
            }),
          )
          .timeout(const Duration(seconds: 60));
    } on SocketException {
      throw const GeminiException('تعذر الاتصال بالإنترنت. تحقق من الشبكة وحاول مجددًا.');
    } on HttpException {
      throw const GeminiException('فشل الاتصال بخادم الذكاء الاصطناعي.');
    } catch (error) {
      throw GeminiException('تعذر تنفيذ الطلب: $error');
    }

    print('Received from Gemini: ${response.body}');
    if (response.statusCode != 200) {
      throw GeminiException(_friendlyError(response.statusCode, response.body));
    }

    final Map<String, dynamic> body;
    try {
      body = jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
    } catch (_) {
      throw const GeminiException('وصل رد غير مفهوم من الخادم.');
    }

    final candidates = body['candidates'];
    if (candidates is List && candidates.isNotEmpty) {
      final first = candidates.first;
      if (first is Map) {
        final content = first['content'];
        if (content is Map) {
          final partsRaw = content['parts'];
          if (partsRaw is List) {
            final buffer = StringBuffer();
            for (final part in partsRaw) {
              if (part is Map && part['text'] is String) {
                buffer.write(part['text']);
              }
            }
            final text = buffer.toString().trim();
            if (text.isNotEmpty) return _decodeJson(text);
          }
        }
      }
    }

    throw const GeminiException('لم يُرجع النموذج أي تحليل. أعد المحاولة أو غيّر النموذج.');
  }

  Map<String, dynamic> _decodeJson(String raw) {
    var text = raw.trim();
    if (text.startsWith('```')) {
      text = text.replaceAll(RegExp(r'^```[a-zA-Z]*'), '').replaceAll('```', '').trim();
    }
    try {
      final decoded = jsonDecode(text);
      if (decoded is Map<String, dynamic>) return decoded;
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (_) {}
    throw const GeminiException('صيغة رد النموذج غير صالحة. أعد المحاولة.');
  }

  String _friendlyError(int statusCode, String body) {
    switch (statusCode) {
      case 400:
        return 'طلب غير صالح أو مفتاح غير صحيح. تحقق من مفتاح Gemini.';
      case 403:
        return 'تم رفض المفتاح. تأكد من تفعيل Generative Language API للمفتاح.';
      case 404:
        return 'اسم النموذج غير موجود. جرّب نموذجًا آخر من الإعدادات.';
      case 429:
        return 'تم تجاوز حصة الاستخدام. انتظر قليلًا أو استخدم مفتاحًا آخر.';
      default:
        final short = body.length > 180 ? '${body.substring(0, 180)}…' : body;
        return 'فشل الخادم (HTTP $statusCode): $short';
    }
  }
}
