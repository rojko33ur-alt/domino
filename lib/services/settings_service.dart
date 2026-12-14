import 'package:shared_preferences/shared_preferences.dart';

import 'gemini_service.dart';

class AppSettings {
  final String apiKey;
  final String model;

  const AppSettings({required this.apiKey, required this.model});

  bool get hasApiKey => apiKey.trim().isNotEmpty;

  AppSettings copyWith({String? apiKey, String? model}) {
    return AppSettings(
      apiKey: apiKey ?? this.apiKey,
      model: model ?? this.model,
    );
  }
}

class SettingsService {
  static const _apiKeyKey = 'gemini_api_key';
  static const _modelKey = 'gemini_model';

  static Future<AppSettings> load() async {
    final prefs = await SharedPreferences.getInstance();
    return AppSettings(
      apiKey: prefs.getString(_apiKeyKey) ?? '',
      model: prefs.getString(_modelKey) ?? GeminiService.defaultModel,
    );
  }

  static Future<void> save(AppSettings settings) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_apiKeyKey, settings.apiKey.trim());
    await prefs.setString(_modelKey, settings.model.trim().isEmpty
        ? GeminiService.defaultModel
        : settings.model.trim());
  }
}
