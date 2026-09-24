/// Centralizes all role string constants and helper checks.
/// Add new roles here — never use raw strings elsewhere in the codebase.
class AppRole {
  AppRole._();

  static const String player = 'player';
  static const String coach = 'coach';
  static const String admin = 'admin';
  static const String owner = 'owner';
  static const String gymAdmin = 'gym_admin';

  /// App-level super admin — can create/manage all gyms.
  /// Set manually in Firestore; never assigned through signup flow.
  static const String superAdmin = 'super_admin';

  /// A meal kitchen. An OUTSIDE business, not a member of any gym.
  ///
  /// Deliberately absent from [privilegedRoles]: privilege here means "may
  /// manage a gym", and a vendor manages nothing but its own menu and its own
  /// orders. Adding it there would hand a supplier the coach and admin
  /// screens — which read the gym's roster — for no reason beyond the word
  /// "privileged" sounding like it fits.
  ///
  /// Granted only by a super admin writing `vendorId` onto the user document;
  /// selfEditableFields() in firestore.rules is an allowlist that omits it,
  /// so this role cannot be self-assigned.
  static const String vendor = 'vendor';

  static bool isVendor(String? role) => role?.toLowerCase() == vendor;

  /// All roles that may access admin/management features.
  static const Set<String> privilegedRoles = {coach, admin, owner, gymAdmin};

  /// Returns true if the given role can access admin/management screens.
  static bool isPrivileged(String? role) =>
      role != null && privilegedRoles.contains(role.toLowerCase());

  /// Roles allowed into AdminDashboardScreen (/admin) specifically. This is
  /// a STRICTER subset of [privilegedRoles] — coach is privileged (can
  /// access coach_dashboard and player management) but NOT admin-level, and
  /// AdminDashboardScreen itself kicks any non-matching role straight back
  /// to /dashboard. Anything that decides whether to show an "open admin
  /// dashboard" button/link, or whether to route into /admin, should check
  /// this — not [isPrivileged] — to avoid showing an entry point that leads
  /// nowhere for coach accounts.
  static bool isAdminLevel(String? role) =>
      role != null && {admin, owner, gymAdmin}.contains(role.toLowerCase());

  /// Returns true if this is the app-level super admin.
  ///
  /// BOTH spellings, deliberately.
  ///
  /// The bootstrap account created by firestore.rules' own "Super Admin
  /// bootstrap" clause is written with role `'SuperAdmin'` (PascalCase), while
  /// [superAdmin] here is `'super_admin'`. Lowercasing PascalCase gives
  /// `'superadmin'` — no underscore — so the old single comparison returned
  /// FALSE for the very account it was meant to recognise.
  ///
  /// firestore.rules and storage.rules both already check the two spellings
  /// explicitly; this brings the Dart side in line with them. Until now the
  /// server would authorise a write that the client had refused to offer.
  static bool isSuperAdmin(String? role) {
    if (role == null) return false;
    final r = role.toLowerCase();
    return r == superAdmin || r == 'superadmin';
  }

  /// Returns true if the given role is a player (regular gym member).
  /// Case-sensitive: role strings are stored/compared verbatim (unlike
  /// [isPrivileged]/[isAdminLevel]/[isSuperAdmin], which normalize case).
  static bool isPlayer(String? role) => role != null && role == player;
}
