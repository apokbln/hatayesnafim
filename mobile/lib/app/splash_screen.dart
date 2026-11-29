import 'package:flutter/material.dart';

import '../core/widgets/common.dart';
import 'theme/app_theme.dart';

/// Android'in turuncu açılış ekranıyla aynı renkte; geçiş kesintisiz görünür.
class SplashScreen extends StatelessWidget {
  const SplashScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.splash,
      body: Stack(
        children: [
          Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(36),
                    boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 24, offset: Offset(0, 10))],
                  ),
                  child: const BrandMark(size: 132),
                ),
                const SizedBox(height: 22),
                Text(
                  'Hatay Mobil Esnafım',
                  textAlign: TextAlign.center,
                  style: Theme.of(
                    context,
                  ).textTheme.headlineMedium?.copyWith(color: Colors.white, fontWeight: FontWeight.w900, letterSpacing: -0.5),
                ),
                const SizedBox(height: 6),
                Text('Mahallenin fırsatları burada', style: TextStyle(color: Colors.white.withValues(alpha: 0.9), fontSize: 15)),
                const SizedBox(height: 32),
                const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white)),
              ],
            ),
          ),
          const Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: SafeArea(
              child: Padding(
                padding: EdgeInsets.only(bottom: 24),
                child: Center(child: DeveloperCredit(logoHeight: 32, labelColor: Colors.white)),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
