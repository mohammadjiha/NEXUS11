part of '../admin_players_view.dart';

// ─── Credentials Dialog ───────────────────────────────────────────────────────
// Shown after player is successfully created so the admin can copy & share
// the login credentials before the sheet closes.

class _CredentialsDialog extends StatelessWidget {
  final String name;
  final String email;
  final String password;

  const _CredentialsDialog({
    required this.name,
    required this.email,
    required this.password,
  });

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: Row(
        children: [
          const AppGlyph(
            PhosphorIconsDuotone.checkCircle,
            color: Hp.goodText,
            size: 22,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              L.t('Player Registered', 'تم تسجيل اللاعب'),
              style: TextStyle(
                color: Hp.ink,
                fontSize: 14.sp,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            L.t(
              'Share these credentials with $name:',
              'شارك بيانات الدخول هذه مع $name:',
            ),
            style: TextStyle(color: Hp.muted, fontSize: 12.sp),
          ),
          const SizedBox(height: 12),
          _credRow(context, L.t('Email', 'البريد الإلكتروني'), email),
          const SizedBox(height: 8),
          _credRow(context, L.t('Password', 'كلمة المرور'), password),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Hp.orange.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: Hp.orange.withValues(alpha: 0.30),
              ),
            ),
            child: Row(
              children: [
                const AppGlyph(
                  PhosphorIconsDuotone.info,
                  color: Hp.orangeText,
                  size: 16,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    L.t(
                      'Player must change this password on first login.',
                      'على اللاعب تغيير كلمة المرور عند أول دخول.',
                    ),
                    style: TextStyle(
                      color: Hp.orangeText,
                      fontSize: 11.5.sp,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(
            L.t('Done', 'تم'),
            style: TextStyle(
              color: Hp.orangeText,
              fontSize: 12.sp,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );
  }

  Widget _credRow(BuildContext context, String label, String value) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: Hp.fill,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(color: Hp.muted, fontSize: 11),
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  style: const TextStyle(
                    color: Hp.ink,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          GestureDetector(
            onTap: () {
              Clipboard.setData(ClipboardData(text: value));
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text('$label copied'),
                  backgroundColor: Hp.ink,
                  duration: const Duration(seconds: 2),
                ),
              );
            },
            child: const AppGlyph(
              PhosphorIconsDuotone.copy,
              color: Hp.muted,
              size: 18,
            ),
          ),
        ],
      ),
    );
  }
}
