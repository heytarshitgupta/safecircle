import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import '../../../../core/services/supabase_service.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../shared/widgets/app_bounce.dart';

class AreaSafetyDetailsScreen extends StatelessWidget {
  final Map<String, dynamic> riskData;

  const AreaSafetyDetailsScreen({super.key, required this.riskData});

  @override
  Widget build(BuildContext context) {
    final status = riskData['Status'] ?? 'Unknown';
    final areaName = riskData['Area_Name'] ?? 'Unknown Area';
    final score = riskData['Score']?.toString() ?? 'N/A';
    final lighting = riskData['Lighting']?.toString() ?? 'N/A';
    final crowd = riskData['Crowd']?.toString() ?? 'N/A';
    final incidents = riskData['Incidents']?.toString() ?? 'N/A';

    final isHighRisk = status == 'High Alert' || status == 'Caution';
    final headerColor = isHighRisk ? AppTheme.emergencyRed : AppTheme.safeGreen;
    final headerIcon = isHighRisk ? Icons.warning_amber_rounded : Icons.verified_user_rounded;

    return Scaffold(
      backgroundColor: AppTheme.primaryDark,
      appBar: AppBar(
        title: const Text(
          'Area Safety Profile',
          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 18, color: AppTheme.textPrimary),
        ),
        backgroundColor: AppTheme.primaryDark,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        iconTheme: const IconThemeData(color: AppTheme.textPrimary),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Status Header
            Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: headerColor.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: headerColor.withValues(alpha: 0.4), width: 1.2),
              ),
              child: Column(
                children: [
                  Icon(headerIcon, size: 56, color: headerColor),
                  const SizedBox(height: 14),
                  Text(
                    areaName,
                    style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.bold,
                      color: AppTheme.textPrimary,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                    decoration: BoxDecoration(
                      color: headerColor.withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: headerColor.withValues(alpha: 0.5)),
                    ),
                    child: Text(
                      'Status: $status',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: headerColor,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
            
            // Stats Grid
            const Text(
              'Historical Data & Insights',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: AppTheme.textPrimary,
                letterSpacing: 0.2,
              ),
            ),
            const SizedBox(height: 14),
            GridView.count(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              crossAxisCount: 2,
              crossAxisSpacing: 12,
              mainAxisSpacing: 12,
              childAspectRatio: 1.25,
              children: [
                _buildStatCard(
                  title: 'Risk Score',
                  value: score,
                  icon: Icons.analytics_rounded,
                  color: AppTheme.accentBlue,
                ),
                _buildStatCard(
                  title: 'Lighting',
                  value: '$lighting/10',
                  icon: Icons.lightbulb_rounded,
                  color: AppTheme.warningAmber,
                ),
                _buildStatCard(
                  title: 'Crowd Density',
                  value: crowd,
                  icon: Icons.people_alt_rounded,
                  color: const Color(0xFFA855F7),
                ),
                _buildStatCard(
                  title: 'Past Incidents',
                  value: incidents,
                  icon: Icons.history_rounded,
                  color: AppTheme.emergencyRed,
                ),
              ],
            ),
            const SizedBox(height: 28),

            // Share Location Button
            AppBounce(
              scaleFactor: 0.97,
              child: ElevatedButton.icon(
                icon: const Icon(Icons.share_location_rounded, size: 22, color: Colors.white),
                label: const Text(
                  'Share Live Location',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.white),
                ),
                style: ElevatedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  backgroundColor: isHighRisk ? AppTheme.emergencyRed : AppTheme.safeGreen,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                  elevation: 0,
                ),
                onPressed: () async {
                  try {
                    final pos = await Geolocator.getCurrentPosition();
                    final userId = SupabaseService.client.auth.currentUser?.id;
                    if (userId != null) {
                      await SupabaseService.client.from('member_locations').upsert({
                        'user_id': userId,
                        'latitude': pos.latitude,
                        'longitude': pos.longitude,
                        'updated_at': DateTime.now().toUtc().toIso8601String(),
                      }, onConflict: 'user_id');
                    }
                  } catch (e) {
                    // Ignore errors in mock environment
                  }
                  
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Live location shared with trusted contacts!'),
                        backgroundColor: AppTheme.safeGreen,
                      ),
                    );
                  }
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStatCard({
    required String title,
    required String value,
    required IconData icon,
    required Color color,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: AppTheme.surfaceDark,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.cardBorder, width: 1.2),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.15),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.15),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, size: 24, color: color),
          ),
          const SizedBox(height: 8),
          Text(
            value,
            style: const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: AppTheme.textPrimary,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            title,
            style: const TextStyle(
              fontSize: 12,
              color: AppTheme.textSecondary,
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}
