import 'package:dispatchpatch/data/api.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Local addresses work for phone, emulator and USB', () {
    expect(Api.localUrl('192.168.1.10'), 'http://192.168.1.10:8000');
    expect(Api.localUrl('http://10.0.2.2:8000/'), 'http://10.0.2.2:8000');
    expect(Api.localUrl('127.0.0.1:8080'), 'http://127.0.0.1:8080');
    for (final invalid in [
      '',
      'example.com',
      '192.168.1.300',
      '172.32.1.1',
      'http://192.168.1.10/path',
    ]) {
      expect(Api.localUrl(invalid), isNull);
    }
    final api = Api()..token = 'old';
    api.changeServer('http://192.168.1.10:8000');
    expect(api.token, isNull);
  });
}
