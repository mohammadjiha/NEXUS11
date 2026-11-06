import 'package:flutter/material.dart';
import 'package:nexus/src/core/design/home_palette.dart';
import '../../../../core/design/app_glyph.dart';

class GymDashboardScreen extends StatelessWidget {
  const GymDashboardScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Dashboard'),
        actions: [
          IconButton(
            icon: const AppGlyph(PhosphorIconsDuotone.user),
            onPressed: () {},
          )
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Hello, Player!',
              style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 24),
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: const Color(0xFF1E1E1E),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: Hp.danger.withValues(alpha: 0.5)),
              ),
              child: const Row(
                children: [
                  AppGlyph(PhosphorIconsDuotone.personSimpleRun, size: 40, color: Hp.danger),
                  SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text("Today's Workout", style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                        SizedBox(height: 4),
                        Text('Chest & Triceps - 45 mins', style: TextStyle(color: Colors.grey)),
                      ],
                    ),
                  ),
                  AppGlyph(PhosphorIconsDuotone.caretRight, matchTextDirection: true, color: Colors.grey),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: const Color(0xFF1E1E1E),
                borderRadius: BorderRadius.circular(16),
              ),
              child: const Row(
                children: [
                  AppGlyph(PhosphorIconsDuotone.forkKnife, size: 40, color: Colors.greenAccent),
                  SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Nutrition Plan', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                        SizedBox(height: 4),
                        Text('2500 kcal • 180g Protein', style: TextStyle(color: Colors.grey)),
                      ],
                    ),
                  ),
                  AppGlyph(PhosphorIconsDuotone.caretRight, matchTextDirection: true, color: Colors.grey),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
