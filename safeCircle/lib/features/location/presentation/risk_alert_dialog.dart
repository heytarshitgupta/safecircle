import 'package:flutter/material.dart';

class RiskAlertDialog extends StatelessWidget {
  final String areaName;
  final String safetyStatus;

  const RiskAlertDialog({
    Key? key,
    required this.areaName,
    required this.safetyStatus,
  }) : super(key: key);

  static Future<void> show(BuildContext context, String area, String status) {
    return showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => RiskAlertDialog(areaName: area, safetyStatus: status),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Styling based on risk level
    final isHighRisk = safetyStatus == 'High Alert' || safetyStatus == 'Caution';
    final iconColor = isHighRisk ? Colors.redAccent : Colors.orange;
    final icon = isHighRisk ? Icons.warning_amber_rounded : Icons.info_outline;

    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Row(
        children: [
          Icon(icon, color: iconColor, size: 28),
          const SizedBox(width: 10),
          const Expanded(
            child: Text(
              'Trusted Contact Alert 📱',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
            ),
          ),
        ],
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'You have entered $areaName.',
            style: const TextStyle(fontSize: 16),
          ),
          const SizedBox(height: 8),
          Text(
            'Historical data indicates this area is currently marked as: $safetyStatus.',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: iconColor,
            ),
          ),
          const SizedBox(height: 16),
          const Text(
            'Would you like to share your current location with your trusted contacts?',
            style: TextStyle(fontSize: 16),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Not Now', style: TextStyle(color: Colors.grey)),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: isHighRisk ? Colors.redAccent : Theme.of(context).primaryColor,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
          onPressed: () {
            // Action to share location with trusted contact
            Navigator.of(context).pop();
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('Live location shared with trusted contacts!'),
                backgroundColor: Colors.green,
              ),
            );
          },
          child: const Text('Share Location'),
        ),
      ],
    );
  }
}
