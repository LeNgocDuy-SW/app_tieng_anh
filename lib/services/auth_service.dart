import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

class AuthResult {
  final bool isSuccess;
  final String? errorMessage;
  final String? username;
  final String? phone;

  AuthResult.success({required this.username, this.phone})
      : isSuccess = true,
        errorMessage = null;

  AuthResult.failure(this.errorMessage)
      : isSuccess = false,
        username = null,
        phone = null;
}

class AuthService {
  static const String _keyIsLoggedIn = 'auth_is_logged_in';
  static const String _keyCurrentUsername = 'auth_current_username';
  static const String _keyCurrentPhone = 'auth_current_phone';
  static const String _keyAccountsJson = 'auth_registered_accounts';

  /// Check if user is currently signed in
  static Future<bool> isLoggedIn() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_keyIsLoggedIn) ?? false;
  }

  /// Get normalized current username (null if not logged in)
  static Future<String?> getCurrentUsername() async {
    final prefs = await SharedPreferences.getInstance();
    final loggedIn = prefs.getBool(_keyIsLoggedIn) ?? false;
    if (!loggedIn) return null;
    final uname = prefs.getString(_keyCurrentUsername);
    return (uname != null && uname.isNotEmpty) ? uname : null;
  }

  /// Storage prefix scoped to the currently logged-in account
  static Future<String> getUserStoragePrefix() async {
    final uname = await getCurrentUsername();
    if (uname == null) return '';
    final sanitized = uname.toLowerCase().replaceAll(RegExp(r'[^a-z0-9_]'), '_');
    return 'u_${sanitized}_';
  }

  /// Get current signed-in user info
  static Future<Map<String, String>?> getCurrentUser() async {
    final prefs = await SharedPreferences.getInstance();
    final loggedIn = prefs.getBool(_keyIsLoggedIn) ?? false;
    if (!loggedIn) return null;

    final username = prefs.getString(_keyCurrentUsername) ?? 'Capy Explorer';
    final phone = prefs.getString(_keyCurrentPhone) ?? '';
    return {'username': username, 'phone': phone};
  }

  /// Register a new account with username, phone, password & confirmPassword
  static Future<AuthResult> register({
    required String username,
    required String phone,
    required String password,
    required String confirmPassword,
  }) async {
    final cleanUsername = username.trim();
    final cleanPhone = phone.trim().replaceAll(RegExp(r'\s+'), '');

    if (cleanUsername.length < 3) {
      return AuthResult.failure('Tên đăng nhập (Username) phải có ít nhất 3 ký tự.');
    }
    if (RegExp(r'\s').hasMatch(cleanUsername)) {
      return AuthResult.failure('Tên đăng nhập không được chứa khoảng trắng.');
    }
    if (!RegExp(r'^(\+?\d{9,12})$').hasMatch(cleanPhone)) {
      return AuthResult.failure('Số điện thoại không hợp lệ (cần 9–12 chữ số).');
    }
    if (password.length < 6) {
      return AuthResult.failure('Mật khẩu phải có ít nhất 6 ký tự.');
    }
    if (password != confirmPassword) {
      return AuthResult.failure('Mật khẩu xác nhận không khớp.');
    }

    final prefs = await SharedPreferences.getInstance();
    final accounts = _loadAccounts(prefs);

    // Check duplicate username or phone
    for (final acc in accounts) {
      if ((acc['username'] ?? '').toLowerCase() == cleanUsername.toLowerCase()) {
        return AuthResult.failure('Tên đăng nhập "$cleanUsername" đã tồn tại.');
      }
      if ((acc['phone'] ?? '') == cleanPhone) {
        return AuthResult.failure('Số điện thoại "$cleanPhone" đã được đăng ký.');
      }
    }

    accounts.add({
      'username': cleanUsername,
      'phone': cleanPhone,
      'password': password,
    });

    await prefs.setString(_keyAccountsJson, jsonEncode(accounts));
    await prefs.setBool(_keyIsLoggedIn, true);
    await prefs.setString(_keyCurrentUsername, cleanUsername);
    await prefs.setString(_keyCurrentPhone, cleanPhone);

    return AuthResult.success(username: cleanUsername, phone: cleanPhone);
  }

  /// Log in using username or phone number and password
  static Future<AuthResult> login({
    required String identifier,
    required String password,
  }) async {
    final cleanId = identifier.trim();
    if (cleanId.isEmpty || password.isEmpty) {
      return AuthResult.failure('Vui lòng nhập đầy đủ tên đăng nhập/SĐT và mật khẩu.');
    }

    final prefs = await SharedPreferences.getInstance();
    final accounts = _loadAccounts(prefs);

    for (final acc in accounts) {
      final matchesUser = (acc['username'] ?? '').toLowerCase() == cleanId.toLowerCase();
      final matchesPhone = (acc['phone'] ?? '') == cleanId;
      if ((matchesUser || matchesPhone) && acc['password'] == password) {
        final uname = acc['username'] ?? cleanId;
        final uphone = acc['phone'] ?? '';
        await prefs.setBool(_keyIsLoggedIn, true);
        await prefs.setString(_keyCurrentUsername, uname);
        await prefs.setString(_keyCurrentPhone, uphone);
        return AuthResult.success(username: uname, phone: uphone);
      }
    }

    // Built-in demo account for quick testing
    if ((cleanId.toLowerCase() == 'capy_learner' || cleanId.toLowerCase() == 'capy_learner@duo.com') &&
        password == 'secret123456') {
      await prefs.setBool(_keyIsLoggedIn, true);
      await prefs.setString(_keyCurrentUsername, 'capy_learner');
      await prefs.setString(_keyCurrentPhone, '0901234567');
      return AuthResult.success(username: 'capy_learner', phone: '0901234567');
    }

    return AuthResult.failure('Tên đăng nhập/SĐT hoặc mật khẩu chưa chính xác. Hãy kiểm tra lại hoặc Đăng ký mới!');
  }

  /// Log in via social shortcut
  static Future<void> loginSocial(String provider) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyIsLoggedIn, true);
    await prefs.setString(_keyCurrentUsername, 'Capy $provider');
    await prefs.setString(_keyCurrentPhone, '');
  }

  /// Sign out current user
  static Future<void> logout() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyIsLoggedIn, false);
    await prefs.remove(_keyCurrentUsername);
    await prefs.remove(_keyCurrentPhone);
  }

  static List<Map<String, String>> _loadAccounts(SharedPreferences prefs) {
    try {
      final raw = prefs.getString(_keyAccountsJson);
      if (raw != null && raw.isNotEmpty) {
        final list = jsonDecode(raw) as List<dynamic>;
        return list.map((e) => Map<String, String>.from(e as Map)).toList();
      }
    } catch (_) {}
    return [];
  }
}

