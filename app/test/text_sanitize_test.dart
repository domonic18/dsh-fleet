import 'package:fleet/client/text_sanitize.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('redactSecrets', () {
    test('已知前缀的凭据留前缀、其余打码', () {
      expect(redactSecrets('key sk-ant-api03-abcdefghijklmnopqrstuvwxyz012345 done'), 'key sk-**** done');
      expect(redactSecrets('ghp_abcdefghijklmnopqrstuvwxyz0123456789'), 'ghp_****');
      expect(redactSecrets('github_pat_11ABCDEFG0abcdefghijklmnopqrstuvwxyz'), 'github_pat_****');
      expect(redactSecrets('AKIAIOSFODNN7EXAMPLE'), 'AKIA****');
      expect(redactSecrets('xoxb-123456789012-abcdefghijkl'), 'xoxb-****');
      expect(redactSecrets('AIzaSyA1234567890abcdefghijklmnopqrstuvw'), 'AIza****');
      expect(
        redactSecrets('eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjM0NSJ9.dBjftJeZ4CVPmB92K27uhbUJU1p1r_wW1gFWFOEjXk'),
        'eyJ****',
      );
      expect(
        redactSecrets('Authorization: Bearer abcdefghijklmnopqrstuvwxyz.0123456789'),
        'Authorization: Bearer ****',
      );
    });

    test('PEM 私钥整块打码，保留头尾', () {
      const pem = 'before\n-----BEGIN RSA PRIVATE KEY-----\nMIIEow\nIBAAKCAQ\n-----END RSA PRIVATE KEY-----\nafter';
      expect(redactSecrets(pem), 'before\n-----BEGIN RSA PRIVATE KEY----- **** -----END RSA PRIVATE KEY-----\nafter');
    });

    test('键名带凭据语义的赋值：值里有字母和数字才打码', () {
      expect(redactSecrets('api_key=abc12345xyz'), 'api_key=****');
      expect(redactSecrets('"clientSecret": "s3cret-value"'), '"clientSecret": "****"');
      expect(redactSecrets('secret_key: "abc12345"'), 'secret_key: "****"');
      expect(redactSecrets('password: hunter2!'), 'password: ****');
      expect(redactSecrets('const token = await getToken()'), 'const token = await getToken()');
      expect(redactSecrets('secret: process.env.SECRET'), 'secret: process.env.SECRET');
      expect(redactSecrets('TOKEN_EXPIRY = 3600'), 'TOKEN_EXPIRY = 3600');
      expect(redactSecrets('tokenizer = "abcdef123456"'), 'tokenizer = "abcdef123456"');
    });

    test('短文本与普通内容原样', () {
      expect(redactSecrets('hello'), 'hello');
      expect(redactSecrets('这是一段普通的中文说明，没有密钥。'), '这是一段普通的中文说明，没有密钥。');
    });
  });

  group('redactDeep', () {
    test('递归处理 Map / List 里的字符串，数字与布尔原样', () {
      final result = redactDeep({
        'text': 'sk-ant-api03-abcdefghijklmnopqrstuvwxyz012345',
        'nested': [
          {'n': 1, 'ok': true},
          'api_key=abc12345xyz',
        ],
      });
      expect(result, {
        'text': 'sk-****',
        'nested': [
          {'n': 1, 'ok': true},
          'api_key=****',
        ],
      });
    });
  });

  group('stripAnsi', () {
    test('剥掉颜色、光标与 OSC 序列；截断的转义不吞掉后面的内容', () {
      expect(stripAnsi('\x1B[32mok\x1B[0m'), 'ok');
      expect(stripAnsi('a\x1B[2Kb\x1B[1;31Hc'), 'abc');
      expect(stripAnsi('\x1B]0;title\x07x\x1B]2;t\x1B\\y'), 'xy');
      expect(stripAnsi('tail\x1B]0;cut-off'), 'tail0;cut-off');
      expect(stripAnsi('\x1B[32'), '\x1B[32');
      expect(stripAnsi('plain'), 'plain');
    });
  });
}
