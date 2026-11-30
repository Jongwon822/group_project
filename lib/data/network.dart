import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';

// 화면에 그대로 보여 줄 수 있는 네트워크 오류

class NetworkException implements Exception {
  final String message;

  const NetworkException(this.message);

  @override
  String toString() => message;
}

class Network {
  static const Duration timeout = Duration(seconds: 10);

  static const NetworkException offline = NetworkException(
      'No internet connection. Please check your Wi-Fi or mobile data.');

  static const NetworkException noResponse = NetworkException(
      'The server is not responding. Please try again in a moment.');

// 와이파이와 모바일 데이터가 모두 꺼져 있으면 false

  static Future<bool> isOnline() async {
    final results = await Connectivity().checkConnectivity();

    return results.any((r) => r != ConnectivityResult.none);
  }

// 오프라인이면 바로, 서버가 10초 안에 응답하지 않으면 NetworkException

  static Future<T> run<T>(Future<T> Function() request) async {
    if (!await isOnline()) throw offline;

    try {
      return await request().timeout(timeout);
    } on TimeoutException {
      throw noResponse;
    }
  }
}
