import 'dart:convert';
import 'dart:developer';
import 'package:http/http.dart' as http;
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'dart:async';
import 'dart:io';
import 'package:group_project/data/network.dart';

// AI 도움 사용 코드
// network 관리 퉁합으로 바꿈
// 효율적 토큰 사용 AI 코드 적용

class OpenRouterService {
  static const String _baseUrl =
      'https://openrouter.ai/api/v1/chat/completions';

  static String get _apiKey => dotenv.env['OPENROUTER_API_KEY'] ?? '';

  static const String defaultModel = 'openrouter/free';

  /// 단일 프롬프트를 보내고 AI의 답변을 받아옵니다.
  static Future<String> sendPrompt({
    required String prompt,
    String? systemPrompt,
    String model = defaultModel,
    int? maxTokens,
    double? temperature,
    String? reasoningEffort, // 'low', 'minimal'
    bool excludeReasoning = false,
  }) {
    return sendChat(
      messages: [
        {'role': 'user', 'content': prompt},
      ],
      systemPrompt: systemPrompt,
      model: model,
      maxTokens: maxTokens,
      temperature: temperature,
      reasoningEffort: reasoningEffort,
      excludeReasoning: excludeReasoning,
    );
  }

  /// 대화 내역(messages)을 포함해 연속 대화를 주고받습니다.
  static const int _maxAttempts = 2;
  static const Duration _retryDelay = Duration(seconds: 1);

  static Future<String> sendChat({
    required List<Map<String, String>> messages,
    String? systemPrompt,
    String model = defaultModel,
    int? maxTokens,
    double? temperature,
    String? reasoningEffort,
    bool excludeReasoning = false,
  }) async {
    if (!await Network.isOnline()) {
      throw Network.offline;
    }

    final fullMessages = <Map<String, String>>[
      if (systemPrompt != null && systemPrompt.trim().isNotEmpty)
        {'role': 'system', 'content': systemPrompt},
      ...messages,
    ];

    // 모델별 파라미터 미지원(400) / 추론 토큰 초과(length) 대응용 상태
    var useTuningParams = true;
    var currentMaxTokens = maxTokens;
    var retriedWithoutTuning = false;
    var retriedExpandedBudget = false;

    for (var attempt = 1;; attempt++) {
      try {
        return await _sendOnce(fullMessages, model, maxTokens: currentMaxTokens,
          temperature: useTuningParams ? temperature : null,
          reasoningEffort: useTuningParams ? reasoningEffort : null,
          excludeReasoning: useTuningParams && excludeReasoning,);
      } catch (e) {

        if (e == _RetryableResponse.unsupportedParams && !retriedWithoutTuning) {
          log('OpenRouter 튜닝 파라미터 미지원(400) 감지 -> 기본 옵션으로 재시도');
          useTuningParams = false;
          retriedWithoutTuning = true;
          continue;
        }

        // 추론 모델이 max_tokens를 모두 소모해 content가 비었으면 한도 해제 후 1회 폴백
        if (e == _RetryableResponse.tokenBudgetExhausted && !retriedExpandedBudget) {
          log('OpenRouter 출력 한도 도달로 빈 응답 감지 -> max_tokens 해제 후 재시도');
          currentMaxTokens = null;
          retriedExpandedBudget = true;
          continue;
        }
        final canRetry = e == Network.noResponse || e is _RetryableResponse;
        if (!canRetry || attempt >= _maxAttempts) {
          if (e is _RetryableResponse) {
            throw e == _RetryableResponse.timeoutLike
                ? Network.noResponse
                : Exception('AI 응답 실패 (상태 코드: ${e.statusCode})');
          }
          rethrow;
        }
        log('OpenRouter 재시도 ($attempt/$_maxAttempts): $e');
        attempt++;
        await Future.delayed(_retryDelay);
      }
    }
  }

  static Future<String> _sendOnce(
    List<Map<String, String>> fullMessages,
      String model, {
        int? maxTokens,
        double? temperature,
        String? reasoningEffort,
        bool excludeReasoning = false,
      }) async {
    try {
      // 필요한 경우에만 경량화 옵션을 요청 body에 포함
      final requestBody = <String, dynamic>{
        'model': model,
        'messages': fullMessages,
        if (maxTokens != null) 'max_tokens': maxTokens,
        if (temperature != null) 'temperature': temperature,
        if (reasoningEffort != null || excludeReasoning)
          'reasoning': {
            if (reasoningEffort != null) 'effort': reasoningEffort,
            if (excludeReasoning) 'exclude': true,
          },
      };

      final response = await http
          .post(
        Uri.parse(_baseUrl),
        headers: {
          'Authorization': 'Bearer $_apiKey',
          'Content-Type': 'application/json',
          'HTTP-Referer': 'https://localhost',
          'X-Title': 'Group Project App',
        },
        body: jsonEncode(requestBody),
      )
          .timeout(const Duration(seconds: 30));

      final String responseBody = utf8.decode(response.bodyBytes);

      if (response.statusCode == 200) {
        final Map<String, dynamic> data = jsonDecode(responseBody);
        final choices = data['choices'] as List?;
        final usedModel = data['model'];
        final finishReason = (choices != null && choices.isNotEmpty)
            ? choices[0]['finish_reason'] as String?
            : null;

        // 실제 라우팅된 모델과 종료 사유 확인용 로그
        log('OpenRouter 응답 (model: $usedModel, finish_reason: $finishReason)');

        if (choices != null && choices.isNotEmpty) {
          final content = choices[0]['message']?['content'] as String?;
          if (content != null && content.trim().isNotEmpty) {
            return content.trim();
          }
          // [추가] max_tokens를 추론에 다 써서 content가 빈 경우 구분
          if (finishReason == 'length' && maxTokens != null) {
            throw _RetryableResponse.tokenBudgetExhausted;
          }
        }
        throw _RetryableResponse.timeoutLike;
      }

      log('OpenRouter API 오류 (${response.statusCode}): $responseBody');

      // 튜닝 파라미터를 보냈을 때 400이 뜨면 폴백 유도
      final hasTuningParams =
          temperature != null || reasoningEffort != null || excludeReasoning;
      if (response.statusCode == 400 && hasTuningParams) {
        throw _RetryableResponse.unsupportedParams;
      }

      if (response.statusCode == 429 || response.statusCode >= 500) {
        throw _RetryableResponse(response.statusCode);
      }
      throw Exception('AI 응답 실패 (상태 코드: ${response.statusCode})');
    } on TimeoutException {
      throw Network.noResponse;
    } on SocketException {
      throw Network.offline;
    } on http.ClientException {
      throw Network.offline;
    }
  }
}

class _RetryableResponse implements Exception {
  final int statusCode;

  const _RetryableResponse(this.statusCode);

  static const _RetryableResponse timeoutLike = _RetryableResponse(0);
  // 파라미터 미지원 / 토큰 예산 소진 구분용 상수
  static const _RetryableResponse unsupportedParams = _RetryableResponse(400);
  static const _RetryableResponse tokenBudgetExhausted = _RetryableResponse(-1);

  @override
  String toString() => 'Retryable response ($statusCode)';
}
