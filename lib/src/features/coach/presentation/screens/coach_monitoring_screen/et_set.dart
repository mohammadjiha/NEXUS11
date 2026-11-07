part of '../coach_monitoring_screen.dart';

enum _EtState { active, wait, skip }

class _EtSet {
  final String w;
  final String r;
  final _EtState state;

  _EtSet(this.w, this.r, this.state);
}
