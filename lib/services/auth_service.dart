import 'package:material_ui/material_ui.dart';

import '../database/database_helper.dart';
import '../models/app_user.dart';

class AuthService extends ChangeNotifier {
  static final AuthService instance = AuthService._internal();

  AuthService._internal();

  AppUser? _currentUser;
  bool _initialized = false;

  AppUser? get currentUser => _currentUser;
  bool get isLoggedIn => _currentUser != null;
  bool get isInitialized => _initialized;

  Future<void> restoreSession() async {
    _currentUser = await DatabaseHelper.instance.getCurrentSessionUser();
    _initialized = true;
    notifyListeners();
  }

  Future<AppUser?> login(String username, String pin) async {
    final user = await DatabaseHelper.instance.authenticate(username, pin);
    if (user != null) {
      _currentUser = user;
      notifyListeners();
    }
    return user;
  }

  Future<void> refreshCurrentUser() async {
    if (_currentUser?.id == null) return;
    final fresh = await DatabaseHelper.instance.getUserById(_currentUser!.id!);
    if (fresh == null || !fresh.isActive) {
      await logout();
      return;
    }
    _currentUser = fresh;
    notifyListeners();
  }

  Future<void> logout() async {
    await DatabaseHelper.instance.clearSession();
    _currentUser = null;
    notifyListeners();
  }
}
