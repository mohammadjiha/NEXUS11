/// How long a sore area is kept out of the plan.
const int kAvoidRegionDays = 14;

/// A stable map key for an exercise name.
String exerciseSlug(String name) {
  final s = name
      .toLowerCase()
      .replaceAll(RegExp('[^a-z0-9]+'), '_')
      .replaceAll(RegExp(r'^_+|_+$'), '');
  return s.isEmpty ? 'x${name.hashCode.abs()}' : s;
}
