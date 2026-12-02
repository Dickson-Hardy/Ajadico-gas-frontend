import '../lib/features/auth/management_credentials.dart';

void main() {
  var checks = 0;
  void check(bool result) {
    if (!result)
      throw StateError('Credential validation check ${checks + 1} failed');
    checks++;
  }

  check(ManagementCredentials.validEmail('director@company.test'));
  check(ManagementCredentials.validEmail(' manager@company.test '));
  for (final value in [
    '',
    'director',
    'x@y',
    'x y@company.test',
    'x@@company.test'
  ]) {
    check(!ManagementCredentials.validEmail(value));
  }
  print('$checks management credential checks passed');
}
