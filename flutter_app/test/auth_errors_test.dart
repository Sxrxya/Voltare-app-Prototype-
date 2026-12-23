import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:voltare_app/services/auth_errors.dart';

void main() {
  test('bootstrap errors never display transport or upstream details', () {
    final options = RequestOptions(path: 'https://example.invalid/private');
    for (final status in [401, 403, 409, 429, 502, 503]) {
      final error = DioException(
        requestOptions: options,
        response: Response(
            requestOptions: options,
            statusCode: status,
            data: {'message': 'sensitive upstream detail'}),
        type: DioExceptionType.badResponse,
      );
      final message = authErrorMessage(error);
      expect(message,
          isNot(contains(RegExp('DioException|https:|sensitive|$status'))));
      if (status == 502) expect(message, contains('profile'));
    }
    expect(authErrorMessage(DioException(requestOptions: options)),
        contains('connection'));
    expect(safeAuthText('DioException [bad response]'), isNot(contains('Dio')));
  });
}
