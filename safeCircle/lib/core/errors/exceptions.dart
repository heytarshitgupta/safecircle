class ServerException implements Exception {
  final String message;
  ServerException([this.message = 'Server Exception']);
}

class NetworkException implements Exception {
  final String message;
  NetworkException([this.message = 'Network Exception']);
}

class AuthException implements Exception {
  final String message;
  AuthException([this.message = 'Auth Exception']);
}

class PermissionException implements Exception {
  final String message;
  PermissionException([this.message = 'Permission Exception']);
}
