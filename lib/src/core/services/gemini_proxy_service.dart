import 'dart:convert';
import 'dart:typed_data';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:nexus/core/localization/app_localizations.dart';
import 'package:nexus/src/core/utils/report_error.dart';

import 'perf.dart';

/// A user-presentable AI failure.
///
/// [message] is already localized and safe to show directly in the UI —
/// screens must never print the raw exception, which surfaced a Dart stack
/// trace to end users.
class AiServiceException implements Exception {
  final String message;

  /// Whether trying again might actually succeed. Quota/credit and
  /// authorization failures are not retryable; upstream outages are.
  final bool retryable;

  const AiServiceException(this.message, {this.retryable = false});

  @override
  String toString() => message;
}

/// Thrown by [GeminiProxy.callJson] when the server doesn't have that
/// function yet (an app update that ships before the functions deploy).
class AiFunctionMissing implements Exception {
  const AiFunctionMissing();
}

/// Calls the secure server-side Gemini proxy (Cloud Functions `geminiGenerate`
/// and `geminiChat`).
///
/// The Gemini API key lives ONLY on the server (functions env / Secret Manager).
/// It is never shipped to, stored in, or read by the client — this is the whole
/// point of routing AI calls through Cloud Functions.
class GeminiProxy {
  static FirebaseFunctions get _functions => FirebaseFunctions.instance;

  /// One-shot generation. [fileBytes] is optional (image / PDF / short video).
  /// Set [jsonOnly] to ask the model to return strict JSON.
  static Future<String> generate({
    required String prompt,
    Uint8List? fileBytes,
    String? mimeType,
    String? model,
    bool jsonOnly = false,
  }) async {
    final callable = _functions.httpsCallable(
      'geminiGenerate',
      options: HttpsCallableOptions(timeout: const Duration(seconds: 120)),
    );
    try {
      final payload = <String, dynamic>{
        'prompt': prompt,
        if (fileBytes != null && mimeType != null)
          'fileBase64': base64Encode(fileBytes),
        'mimeType': ?mimeType,
        if (model != null && model.isNotEmpty) 'model': model,
        'jsonOnly': jsonOnly,
      };
      final res = await Perf.trace(
        'ai_generate',
        () => callable.call<dynamic>(payload),
        attributes: {'file': fileBytes != null ? 'yes' : 'no'},
      );
      return _readText(res.data);
    } catch (e) {
      throw _mapError(e);
    }
  }

  /// Multi-turn chat. Each [history] entry is
  /// `{'role': 'user' | 'model', 'text': '...'}`. [ownModelOnly] asks NEXUS's
  /// own fine-tuned model alone: the reply is '' when it is off or fails, for
  /// text the app already has a built-in fallback for.
  static Future<String> chat({
    required String message,
    String? systemInstruction,
    List<Map<String, String>> history = const [],
    String? model,
    bool ownModelOnly = false,
  }) async {
    final callable = _functions.httpsCallable(
      'geminiChat',
      options: HttpsCallableOptions(),
    );
    try {
      final payload = <String, dynamic>{
        'message': message,
        if (systemInstruction != null && systemInstruction.isNotEmpty)
          'systemInstruction': systemInstruction,
        'history': history,
        if (model != null && model.isNotEmpty) 'model': model,
        // NEXUS's own model only, never Gemini: '' when it is off or fails.
        if (ownModelOnly) 'ownModelOnly': true,
      };
      final res = await Perf.trace('ai_chat', () => callable.call<dynamic>(payload));
      return _readText(res.data);
    } catch (e) {
      throw _mapError(e);
    }
  }

  static DateTime? _lastWarm;

  /// Wakes NEXUS's own model on the server (Cloud Run) so the next chat
  /// message doesn't also wait for its cold start. Fire and forget: never
  /// throws, and asks at most once every few minutes.
  static void warmUp() {
    final now = DateTime.now();
    if (_lastWarm != null &&
        now.difference(_lastWarm!) < const Duration(minutes: 4)) {
      return;
    }
    _lastWarm = now;
    try {
      _functions
          .httpsCallable(
            'warmNexusLlm',
            options: HttpsCallableOptions(),
          )
          .call<dynamic>()
          .then<void>((_) {}, onError: (Object _) {});
    } catch (caught) {
      logIgnoredError(caught, 'core.gemini_proxy_service');
      // FirebaseFunctions.instance throws synchronously when Firebase isn't
      // initialised (widget tests, a failed start-up). A warm-up is only a
      // nicety, so it stays silent rather than breaking the screen's initState.
    }
  }

  /// Calls an AI callable that answers with structured data rather than text
  /// (e.g. `analyzeFoodPhoto`). Errors are mapped like [generate]'s. A
  /// function that isn't deployed yet throws [AiFunctionMissing], so the
  /// caller can fall back to an older path.
  static Future<Map<String, dynamic>> callJson(
    String name,
    Map<String, dynamic> data, {
    Duration timeout = const Duration(seconds: 60),
  }) async {
    final callable = _functions.httpsCallable(
      name,
      options: HttpsCallableOptions(timeout: timeout),
    );
    try {
      final res = await callable.call<dynamic>(data);
      // The plugin hands back Map<Object?, Object?> all the way down.
      final decoded = jsonDecode(jsonEncode(res.data));
      return decoded is Map<String, dynamic> ? decoded : <String, dynamic>{};
    } on FirebaseFunctionsException catch (e) {
      if (e.code == 'not-found' || e.code == 'unimplemented') {
        throw const AiFunctionMissing();
      }
      throw _mapError(e);
    } catch (e) {
      throw _mapError(e);
    }
  }

  static String _readText(dynamic data) {
    if (data is Map && data['text'] != null) return data['text'].toString();
    return '';
  }

  /// Translates a Cloud Functions failure into a message worth showing a user.
  ///
  /// The server sends stable sentinel strings (AI_QUOTA_EXCEEDED, …) rather
  /// than prose, so the wording lives here on the client and can be localized
  /// without redeploying functions.
  static AiServiceException _mapError(Object e) {
    if (e is FirebaseFunctionsException) {
      // The super admin's switches (functions/ai.js _assertAiAllowed).
      if (e.message == 'AI_DISABLED_USER') {
        return AiServiceException(
          L.t('AI features are turned off on your account. Contact support.', 'ميزات الذكاء الاصطناعي موقوفة على حسابك. تواصل مع الدعم.'),
        );
      }
      if (e.message == 'AI_DISABLED_GLOBAL') {
        return AiServiceException(
          L.t('AI features are paused for now. Try again later.', 'ميزات الذكاء الاصطناعي موقوفة مؤقتاً. جرّب بعدين.'),
        );
      }
      switch (e.code) {
        case 'resource-exhausted':
          // Two different failures share this code: the per-user rate limiter
          // (the user clicked too fast — recoverable in seconds) and upstream
          // quota/credit exhaustion (nothing the user can do). They're told
          // apart by the server's sentinel message.
          final msg = e.message ?? '';
          // The daily ceilings (functions/ai.js _aiCaps).
          if (msg == 'AI_DAILY_LIMIT') {
            return AiServiceException(
              L.t("You've used today's AI allowance. It resets at midnight.", 'خلّصت حصتك اليومية من الذكاء الاصطناعي. بتتجدّد الساعة 12 بالليل.'),
            );
          }
          if (msg == 'AI_BUDGET_REACHED') {
            return AiServiceException(
              L.t('AI features are paused for the rest of today. Try again tomorrow.', 'ميزات الذكاء الاصطناعي موقوفة لباقي اليوم. جرّب بكرا.'),
            );
          }
          if (msg.startsWith('AI_RATE_LIMITED')) {
            final secs = msg.split(':').length > 1 ? msg.split(':')[1] : '';
            return AiServiceException(
              secs.isEmpty
                  ? L.t('Too many requests in a short time. Wait a moment and try again.', 'طلبات كثيرة خلال وقت قصير. انتظر قليلاً وحاول مجدداً.')
                  : L.t('Too many requests in a short time. Wait $secs seconds and try again.', 'طلبات كثيرة خلال وقت قصير. انتظر $secs ثانية وحاول مجدداً.'),
              retryable: true,
            );
          }
          return AiServiceException(
            L.t('The AI service is unavailable right now because its credit has run out. Please try again later.', 'خدمة الذكاء الاصطناعي غير متاحة حالياً بسبب انتهاء الرصيد. '
            'يرجى المحاولة لاحقاً.'),
          );
        case 'permission-denied':
          return AiServiceException(
            L.t("The AI service isn't enabled right now. Contact support.", 'خدمة الذكاء الاصطناعي غير مُفعّلة حالياً. تواصل مع الدعم.'),
          );
        case 'failed-precondition':
          return AiServiceException(
            L.t("The AI service isn't set up correctly. Contact support.", 'خدمة الذكاء الاصطناعي غير مهيأة بشكل صحيح. تواصل مع الدعم.'),
          );
        case 'unavailable':
          return AiServiceException(
            L.t("Couldn't reach the AI service. Check your connection and try again.", 'تعذّر الوصول لخدمة الذكاء الاصطناعي. تحقق من اتصالك وحاول مجدداً.'),
            retryable: true,
          );
        case 'deadline-exceeded':
          return AiServiceException(
            L.t('This took too long. Please try again.', 'استغرقت العملية وقتاً طويلاً. حاول مرة أخرى.'),
            retryable: true,
          );
        case 'unauthenticated':
          return AiServiceException(
            L.t('Your session has ended. Please sign in again.', 'انتهت جلستك. سجّل الدخول مرة أخرى.'),
          );
      }
    }
    return AiServiceException(
      L.t('Something went wrong. Please try again.', 'تعذّر إتمام العملية. حاول مرة أخرى.'),
      retryable: true,
    );
  }
}
