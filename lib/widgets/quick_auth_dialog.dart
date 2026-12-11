import 'package:flutter/material.dart';
import '../services/auth_service.dart';
import '../theme/app_theme.dart';

/// Prompts for Admin/Manager credentials so Flutter acquires a signed JWT for protected edits.
Future<bool> showQuickAuthDialog(BuildContext context) async {
  final auth = AuthService();
  final loginCtrl = TextEditingController(
    text: auth.currentUser.loginId.isNotEmpty && auth.currentUser.loginId != 'guest'
        ? auth.currentUser.loginId
        : 'admin 1',
  );
  final pwCtrl = TextEditingController();
  bool submitting = false;
  bool obscure = true;
  String? errorMsg;

  final result = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setModalState) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Row(
          children: [
            Icon(Icons.lock_outline, color: AppTheme.primaryContainer, size: 20),
            SizedBox(width: 8),
            Text('Admin / Manager Sign-In', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          ],
        ),
        content: SizedBox(
          width: 360,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Sign in with your password to authorize saving settings, room rates, staff, or OTA connections.',
                style: TextStyle(fontSize: 12, color: AppTheme.textSecondary),
              ),
              const SizedBox(height: 12),
              if (errorMsg != null) ...[
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.red.shade50,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.red.shade200),
                  ),
                  child: Text(errorMsg!, style: TextStyle(fontSize: 11.5, color: Colors.red.shade800)),
                ),
                const SizedBox(height: 10),
              ],
              const Text('Login ID', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
              const SizedBox(height: 4),
              TextField(
                controller: loginCtrl,
                decoration: const InputDecoration(hintText: 'admin 1, admin 2, or manager'),
              ),
              const SizedBox(height: 10),
              const Text('Password', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
              const SizedBox(height: 4),
              TextField(
                controller: pwCtrl,
                obscureText: obscure,
                decoration: InputDecoration(
                  hintText: 'Enter password',
                  suffixIcon: IconButton(
                    icon: Icon(obscure ? Icons.visibility : Icons.visibility_off, size: 18),
                    onPressed: () => setModalState(() => obscure = !obscure),
                  ),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: submitting
                ? null
                : () async {
                    setModalState(() {
                      submitting = true;
                      errorMsg = null;
                    });
                    final res = await auth.loginWithCredentials(loginCtrl.text.trim(), pwCtrl.text);
                    if (!ctx.mounted) return;
                    if (res['success'] == true) {
                      Navigator.pop(ctx, true);
                    } else {
                      setModalState(() {
                        submitting = false;
                        errorMsg = res['error']?.toString() ?? 'Invalid credentials';
                      });
                    }
                  },
            style: ElevatedButton.styleFrom(backgroundColor: AppTheme.primaryContainer, foregroundColor: Colors.white),
            child: Text(submitting ? 'Signing in...' : 'Sign In & Unlock'),
          ),
        ],
      ),
    ),
  );

  return result == true;
}
