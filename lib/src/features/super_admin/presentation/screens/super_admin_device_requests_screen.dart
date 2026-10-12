import 'package:flutter/material.dart';

import '../../../device_lock/device_requests_screen.dart';

/// Super Admin: every player waiting for a new phone to be approved — the
/// same screen a gym's admin sees for their own gym (DeviceRequestsScreen),
/// with device names, the account's history, approve / reject / unbind.
class SuperAdminDeviceRequestsScreen extends StatelessWidget {
  const SuperAdminDeviceRequestsScreen({super.key});

  @override
  Widget build(BuildContext context) => const DeviceRequestsScreen();
}
