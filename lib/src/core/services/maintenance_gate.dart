/// The super admin's maintenance switch (config/app.maintenance), as the
/// router last saw it. A plain static holder for the same reason as
/// ForceUpdateGate: the router's redirect and the maintenance screen read it
/// synchronously. Kept live by the auth notifier in app_router.dart.
abstract final class MaintenanceGate {
  static bool on = false;
  static String message = '';
}
