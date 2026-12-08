import 'dart:convert';
import 'dart:developer';
import 'package:http/http.dart' as http;
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'dart:async';
import 'dart:io';
import 'package:group_project/data/network.dart';

// AI 도움 사용 코드
// network 관리 통합으로 바꿈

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
    double? temperature,
  }) {
    return sendChat(
      messages: [
        {'role': 'user', 'content': prompt},
      ],
      systemPrompt: systemPrompt,
      model: model,
      temperature: temperature,
    );
  }

  /// 대화 내역(messages)을 포함해 연속 대화를 주고받습니다.
  static const int _maxAttempts = 2;
  static const Duration _retryDelay = Duration(seconds: 2);
  static const Duration _requestTimeout = Duration(seconds: 30);

  static Future<String> sendChat({
    required List<Map<String, String>> messages,
    String? systemPrompt,
    String model = defaultModel,
    double? temperature,
  }) async {
    if (!await Network.isOnline()) {
      throw Network.offline;
    }

    final fullMessages = <Map<String, String>>[
      if (systemPrompt != null && systemPrompt.trim().isNotEmpty)
        {'role': 'system', 'content': systemPrompt},
      ...messages,
    ];

    var useTuningParams = true;
    var retriedWithoutTuning = false;

    for (var attempt = 1;;) {
      try {
        return await _sendOnce(
          fullMessages,
          model,
          temperature: useTuningParams ? temperature : null,
        );
      } catch (e) {
        // 일부 무료 모델이 temperature에 400을 반환하면 옵션 제거 후 즉시 1회 폴백
        if (e == _RetryableResponse.unsupportedParams &&
            !retriedWithoutTuning) {
          log('OpenRouter 파라미터 미지원(400) 감지 -> 기본 옵션으로 재시도');
          useTuningParams = false;
          retriedWithoutTuning = true;
          continue;
        }

        final canRetry = e == Network.noResponse || e is _RetryableResponse;
        if (!canRetry || attempt >= _maxAttempts) {
          if (e is _RetryableResponse) {
            throw e == _RetryableResponse.emptyContent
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
    double? temperature,
  }) async {
    try {
      final requestBody = <String, dynamic>{
        'model': model,
        'messages': fullMessages,
        if (temperature != null) 'temperature': temperature,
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
          .timeout(_requestTimeout);

      final String responseBody = utf8.decode(response.bodyBytes);

      if (response.statusCode == 200) {
        final Map<String, dynamic> data = jsonDecode(responseBody);
        final choices = data['choices'] as List?;
        final usedModel = data['model'];
        final finishReason = (choices != null && choices.isNotEmpty)
            ? choices[0]['finish_reason'] as String?
            : null;

        log('OpenRouter 응답 (model: $usedModel, finish_reason: $finishReason)');

        if (choices != null && choices.isNotEmpty) {
          final content = choices[0]['message']?['content'] as String?;
          if (content != null && content.trim().isNotEmpty) {
            return content.trim();
          }
        }
        log('OpenRouter HTTP 200 빈 응답 감지 (model: $usedModel, finish_reason: $finishReason)');
        throw _RetryableResponse.emptyContent;
      }

      log('OpenRouter API 오류 (${response.statusCode}): $responseBody');

      if (response.statusCode == 400 && temperature != null) {
        throw _RetryableResponse.unsupportedParams;
      }

      if (response.statusCode == 408 ||
          response.statusCode == 429 ||
          response.statusCode >= 500) {
        throw _RetryableResponse(response.statusCode);
      }
      throw Exception('AI 응답 실패 (상태 코드: ${response.statusCode})');
    } on TimeoutException {
      log('OpenRouter 요청 타임아웃 (${_requestTimeout.inSeconds}초 초과)');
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

  static const _RetryableResponse emptyContent = _RetryableResponse(0);
  static const _RetryableResponse unsupportedParams = _RetryableResponse(400);

  @override
  String toString() => statusCode == 0
      ? 'Empty content response'
      : 'Retryable response ($statusCode)';
}
