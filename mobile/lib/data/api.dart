import 'package:dio/dio.dart';
import '../domain/models.dart';

class Api {
  final dio = Dio(
    BaseOptions(
      baseUrl: const String.fromEnvironment(
        'API_URL',
        defaultValue: 'http://10.0.2.2:8000',
      ),
      connectTimeout: const Duration(seconds: 5),
      receiveTimeout: const Duration(seconds: 90),
    ),
  );
  static String? localUrl(String input) {
    final value = input.trim();
    final uri = Uri.tryParse(value.contains('://') ? value : 'http://$value');
    if (uri == null ||
        uri.scheme != 'http' ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        (uri.path.isNotEmpty && uri.path != '/') ||
        (uri.hasPort && (uri.port < 1 || uri.port > 65535))) {
      return null;
    }
    final ip = uri.host.split('.').map(int.tryParse).toList();
    if (ip.length != 4 || ip.any((n) => n == null || n < 0 || n > 255)) {
      return null;
    }
    if (!(ip[0] == 10 ||
        ip[0] == 127 ||
        (ip[0] == 192 && ip[1] == 168) ||
        (ip[0] == 172 && ip[1]! >= 16 && ip[1]! <= 31))) {
      return null;
    }
    return 'http://${ip.join(".")}:${uri.hasPort ? uri.port : 8000}';
  }

  String get address => dio.options.baseUrl;
  void changeServer(String address) {
    token = null;
    dio.options.baseUrl = address;
  }

  String? token;
  Future<Json> call(String path, [Json? body]) async {
    final response = await dio.request<Json>(
      path,
      data: body,
      options: Options(
        method: body == null ? 'GET' : 'POST',
        headers: ifToken(),
      ),
    );
    return response.data!;
  }

  Json ifToken() => token == null ? {} : {'Authorization': 'Bearer $token'};
}
