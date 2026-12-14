import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'game/domino_engine.dart';
import 'models/analysis.dart';
import 'services/capture_service.dart';
import 'services/gemini_service.dart';
import 'services/settings_service.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const DominoCoachApp());
}

class DominoCoachApp extends StatelessWidget {
  const DominoCoachApp({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF00695C),
      brightness: Brightness.dark,
    );
    return MaterialApp(
      title: 'مساعد دومينو Pito',
      debugShowCheckedModeBanner: false,
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: scheme,
        scaffoldBackgroundColor: const Color(0xFF101514),
        inputDecorationTheme: const InputDecorationTheme(
          border: OutlineInputBorder(),
        ),
      ),
      builder: (context, child) => Directionality(
        textDirection: TextDirection.rtl,
        child: child ?? const SizedBox.shrink(),
      ),
      home: const CoachScreen(),
    );
  }
}

class CoachScreen extends StatefulWidget {
  const CoachScreen({super.key});

  @override
  State<CoachScreen> createState() => _CoachScreenState();
}

class _CoachScreenState extends State<CoachScreen> {
  final _apiKeyController = TextEditingController();
  final _capture = CaptureService();
  final _gemini = GeminiService();
  bool _busy = false;
  bool _testing = false;
  bool _keyValidated = false;
  String _keyStatus = '';
  Color? _keyStatusColor;
  String _output = 'أي نص أو رد يستلمه التطبيق من Gemini سيظهر هنا.';

  @override
  void initState() {
    super.initState();
    SettingsService.load().then((settings) {
      if (mounted) _apiKeyController.text = settings.apiKey;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await _capture.requestOverlay();
    });
  }

  @override
  void dispose() {
    _capture.stop();
    _apiKeyController.dispose();
    super.dispose();
  }

  Future<void> _testKey() async {
    final apiKey = _apiKeyController.text.trim();
    setState(() {
      _testing = true;
      _keyValidated = false;
      _keyStatus = '';
      _output = 'جارٍ فحص مفتاح Gemini والاتصال بالشبكة…';
    });
    try {
      await _gemini.testKey(apiKey: apiKey);
      await SettingsService.save(AppSettings(
        apiKey: apiKey,
        model: GeminiService.defaultModel,
      ));
      await _capture.logTest(true);
      if (!mounted) return;
      setState(() {
        _keyValidated = true;
        _keyStatus = '✅ المفتاح صحيح والاتصال ناجح';
        _keyStatusColor = Colors.greenAccent;
        _output = 'تم التحقق من المفتاح. يمكنك الآن بدء التحليل.';
      });
    } catch (error) {
      await _capture.logTest(false, error.toString());
      if (!mounted) return;
      setState(() {
        _keyValidated = false;
        _keyStatus = '❌ المفتاح غير صحيح أو هناك مشكلة في الشبكة';
        _keyStatusColor = Colors.redAccent;
        _output = error.toString();
      });
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  Future<void> _analyze({bool immediate = false}) async {
    final apiKey = _apiKeyController.text.trim();
    if (apiKey.isEmpty) {
      setState(() => _output = 'أدخل مفتاح Gemini API أولًا.');
      return;
    }
    if (!_keyValidated) {
      setState(() => _output = 'اضغط «فحص المفتاح» وانتظر نجاح الفحص أولًا.');
      return;
    }

    setState(() {
      _busy = true;
      _output = immediate ? 'جارٍ اختبار الكاميرا…' : 'جارٍ المراقبة…';
    });

    try {
      await SettingsService.save(AppSettings(
        apiKey: apiKey,
        model: GeminiService.defaultModel,
      ));
      final started = await _capture.start();
      if (!started) {
        throw const CaptureException('لم يُمنح إذن تسجيل الشاشة.');
      }
      if (!mounted) return;
      if (immediate) {
        setState(() => _output = 'جارٍ التقاط صورة فورية وإرسالها إلى Gemini…');
      } else {
        setState(() {
          _output = 'جاري تصوير الشاشة... يرجى فتح اللعبة الآن، ثم اضغط '
              '«تحليل الآن» من إشعار التطبيق.';
        });
        await _capture.showAdvice(
          'جاهز لالتقاط Pito. اضغط «تحليل الآن» من الإشعار.',
        );
      }

      final image = await _capture.capture(immediate: immediate);
      if (!mounted) return;
      setState(() => _output = 'تم الالتقاط. جارٍ إرسال الصورة إلى Gemini…');
      await _capture.showAdvice('تم الالتقاط. جارٍ التحليل عبر Gemini…');

      final json = await _gemini.analyzeImage(
        imageBytes: image,
        apiKey: apiKey,
      );
      await _capture.logAnalysis(json.toString());
      final parsed = AnalysisResult.fromGemini(
        json,
        source: 'لقطة شاشة',
        rawText: '',
      );
      final advice = _buildAdvice(parsed);
      if (!mounted) return;
      setState(() => _output = advice);
      await _capture.showAdvice(advice);
    } catch (error) {
      if (mounted) setState(() => _output = error.toString());
      await _capture.showAdvice(error.toString());
    } finally {
      await _capture.stop();
      if (mounted) setState(() => _busy = false);
    }
  }

  String _buildAdvice(AnalysisResult result) {
    if (result.myHand.isEmpty) {
      return 'لم يتعرف Gemini على قطع يدك بوضوح. أعد الالتقاط بصورة أوضح '
          'واجعل جميع القطع والطاولة ظاهرة.';
    }

    final best = DominoEngine.best(
      result.myHand,
      leftEnd: result.leftEnd,
      rightEnd: result.rightEnd,
      required: result.requiredTile,
    );
    if (best == null) {
      return 'تمت قراءة ${result.myHand.length} قطعة، لكن لا توجد حركة قانونية '
          'مطابقة لأطراف الطاولة المقروءة. تحقق من وضوح الصورة.';
    }

    final side = best.side == 'left' ? 'اليسار' : 'اليمين';
    final confidence = (result.confidence * 100).round();
    final alternatives = DominoEngine.legalMoves(
      result.myHand,
      leftEnd: result.leftEnd,
      rightEnd: result.rightEnd,
      required: result.requiredTile,
    ).where((move) => move.tile != best.tile || move.side != best.side)
        .take(3)
        .map((move) =>
            '${move.tile.label} (${move.side == 'left' ? 'يسار' : 'يمين'})')
        .join('، ');

    return 'أفضل حركة: ${best.tile.label} على $side\n\n'
        'السبب: التخلص من ${best.tile.pips} نقاط وتقليل ثقل اليد، '
        'مع إبقاء ${best.note.replaceAll('تتركّز النقاط في اليد: ', '')} نقطة بعد الحركة.\n\n'
        '${alternatives.isEmpty ? '' : 'بدائل قانونية: $alternatives\n\n'}'
        'الثقة في قراءة الصورة: $confidence%.\n'
        'تم التحقق من الحركة واختيارها بواسطة محرك قواعد الدومينو المحلي.';
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('مساعد دومينو Pito'),
        centerTitle: true,
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(18),
          children: [
            const Text(
              'يلتقط الشاشة عند طلبك من الإشعار، ويحللها دون التحكم في اللعبة.',
              style: TextStyle(height: 1.6),
            ),
            const SizedBox(height: 18),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: TextField(
                    controller: _apiKeyController,
                    obscureText: true,
                    enabled: !_busy && !_testing,
                    textDirection: TextDirection.ltr,
                    onChanged: (_) => setState(() {
                      _keyValidated = false;
                      _keyStatus = '';
                    }),
                    decoration: const InputDecoration(
                      labelText: 'مفتاح Gemini API',
                      hintText: 'AIza…',
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  width: 112,
                  height: 56,
                  child: OutlinedButton(
                    onPressed: (_busy || _testing) ? null : _testKey,
                    child: Text(_testing ? 'جارٍ…' : 'فحص المفتاح'),
                  ),
                ),
              ],
            ),
            if (_keyStatus.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(
                  _keyStatus,
                  style: TextStyle(
                    color: _keyStatusColor,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: (_busy || _testing) ? null : _analyze,
              icon: const Icon(Icons.auto_awesome),
              label: Text(_busy ? 'جارٍ التنفيذ…' : 'بدء التحليل'),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(54),
              ),
            ),
            if (_busy) ...[
              const SizedBox(height: 16),
              const LinearProgressIndicator(),
            ],
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: (_busy || _testing)
                  ? null
                  : () => _analyze(immediate: true),
              icon: const Icon(Icons.photo_camera),
              label: const Text('اختبار الكاميرا والإرسال فورًا'),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(50),
              ),
            ),
            const SizedBox(height: 20),
            Container(
              height: 280,
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                border: Border.all(color: scheme.primary),
                borderRadius: BorderRadius.circular(14),
              ),
              child: SingleChildScrollView(
                child: SelectableText(
                  _output,
                  style: const TextStyle(fontSize: 17, height: 1.8),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
