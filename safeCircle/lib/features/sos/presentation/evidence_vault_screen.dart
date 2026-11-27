import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:video_player/video_player.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:permission_handler/permission_handler.dart';
import '../../../../core/services/supabase_service.dart';
import '../../../../services/evidence_recorder_service.dart';
import '../data/models/evidence_item.dart';
import 'package:share_plus/share_plus.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../shared/widgets/app_bounce.dart';

class EvidenceVaultScreen extends StatefulWidget {
  const EvidenceVaultScreen({super.key});

  @override
  State<EvidenceVaultScreen> createState() => _EvidenceVaultScreenState();
}

class _EvidenceVaultScreenState extends State<EvidenceVaultScreen> {
  List<EvidenceItem> _supabaseEvidence = [];
  bool _isLoadingVault = true;
  StreamSubscription<List<Map<String, dynamic>>>? _subscription;
  final EvidenceRecorderService _evidenceService = EvidenceRecorderService();

  @override
  void initState() {
    super.initState();
    _fetchSupabaseEvidence();
    _evidenceService.addListener(_onLocalEvidenceUpdate);
  }

  void _onLocalEvidenceUpdate() {
    if (mounted) setState(() {});
  }

  List<EvidenceItem> get _combinedEvidence {
    final combined = <String, EvidenceItem>{};
    for (var item in _supabaseEvidence) {
      combined[item.id] = item;
    }
    for (var item in _evidenceService.evidenceHistory) {
      combined[item.id] = item;
    }
    final result = combined.values.toList();
    result.sort((a, b) => b.timestamp.compareTo(a.timestamp));
    return result;
  }

  Future<void> _fetchSupabaseEvidence() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final circleId = prefs.getString('active_circle_id');
      if (circleId == null) {
        setState(() => _isLoadingVault = false);
        return;
      }

      // Supabase query to get evidence recordings
      // Using .stream for live real-time refresh (RLS applies automatically)
      _subscription = SupabaseService.client
          .from('evidence_recordings')
          .stream(primaryKey: ['id'])
          .eq('circle_id', circleId)
          .order('recorded_at', ascending: false)
          .listen((List<Map<String, dynamic>> response) {
        final List<EvidenceItem> loaded = response.map((row) {
          return EvidenceItem(
            id: row['id']?.toString() ?? DateTime.now().millisecondsSinceEpoch.toString(),
            filePath: row['file_url'] as String,
            type: (row['file_url'] as String).endsWith('.mp4') ? 'video' : 'audio',
            timestamp: row['recorded_at'] as String,
            durationSeconds: row['duration_seconds'] as int? ?? 0,
            fileSizeBytes: row['size_bytes'] as int? ?? 0,
            userId: row['user_id'] as String? ?? '',
          );
        }).toList();

        if (mounted) {
          setState(() {
            _supabaseEvidence = loaded;
            _isLoadingVault = false;
          });
        }
      });
    } catch (e) {
      if (mounted) {
        setState(() => _isLoadingVault = false);
      }
    }
  }
  @override
  void dispose() {
    _evidenceService.removeListener(_onLocalEvidenceUpdate);
    _subscription?.cancel();
    super.dispose();
  }

  Future<void> _requestPermissions() async {
    final granted = await Permission.camera.request().isGranted && await Permission.microphone.request().isGranted;
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            granted
                ? '✅ All required permissions granted!'
                : '⚠️ Permissions denied. Please enable camera and microphone in device settings.',
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          backgroundColor: granted ? const Color(0xFF10B981) : const Color(0xFFEF4444),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  void _playItem(EvidenceItem item) {
    bool isNetwork = item.filePath.startsWith('http');
    if (!isNetwork && !File(item.filePath).existsSync()) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('⚠️ File not found on local storage. It may have been recorded on another device.'),
          backgroundColor: Color(0xFFEF4444),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    if (item.type == 'audio') {
      showModalBottomSheet(
        context: context,
        backgroundColor: const Color(0xFF0F172A),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
        builder: (_) => _AudioPlayerBottomSheet(item: item),
      );
    } else {
      showDialog(
        context: context,
        builder: (_) => _VideoPlayerDialog(filePath: item.filePath, item: item),
      );
    }
  }

  Future<void> _exportItem(EvidenceItem item) async {
    bool isNetwork = item.filePath.startsWith('http');
    if (!isNetwork && !File(item.filePath).existsSync()) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('⚠️ File not found on local storage.'),
            backgroundColor: Color(0xFFEF4444),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
      return;
    }
    await SharePlus.instance.share(ShareParams(files: [XFile(item.filePath)], text: 'SafeCircle Evidence Audit Log'));
  }

  Future<void> _deleteItem(EvidenceItem item) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: const Color(0xFF1E293B),
        title: const Text('Delete Recording?', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
        content: const Text(
          'This will permanently remove the evidence recording file from local storage.',
          style: TextStyle(color: Color(0xFFCBD5E1)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel', style: TextStyle(color: Color(0xFF94A3B8))),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFEF4444), foregroundColor: Colors.white),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirm == true) {
      // Just delete locally if we are the owner? We can just delete from the UI for now
      // RLS might block deletion anyway, so we just remove from the list
      setState(() {
        _supabaseEvidence.removeWhere((e) => e.id == item.id);
      });
      // Best effort delete local
      final file = File(item.filePath);
      if (file.existsSync()) {
        try {
          await file.delete();
        } catch (_) {}
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    Map<String, List<EvidenceItem>> grouped = {};
    final combinedItems = _combinedEvidence;

    for (var item in combinedItems) {
      try {
        final dt = DateTime.parse(item.timestamp).toUtc().add(const Duration(hours: 5, minutes: 30));
        final now = DateTime.now().toUtc().add(const Duration(hours: 5, minutes: 30));
        final today = DateTime(now.year, now.month, now.day);
        final yesterday = today.subtract(const Duration(days: 1));
        final itemDate = DateTime(dt.year, dt.month, dt.day);

        String groupKey;
        if (itemDate == today) {
          groupKey = 'TODAY';
        } else if (itemDate == yesterday) {
          groupKey = 'YESTERDAY';
        } else {
          final months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
          groupKey = '${months[dt.month - 1]} ${dt.day}'.toUpperCase();
        }
        grouped.putIfAbsent(groupKey, () => []).add(item);
      } catch (_) {
        grouped.putIfAbsent('UNKNOWN DATE', () => []).add(item);
      }
    }

    final canvasColor = AppTheme.getCanvasColor(context);
    final textPrimary = AppTheme.getTextPrimary(context);

    return Scaffold(
      backgroundColor: canvasColor,
      appBar: AppBar(
        backgroundColor: canvasColor,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        title: Text(
          'Evidence Vault',
          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 18, color: textPrimary),
        ),
        iconTheme: IconThemeData(color: textPrimary),
        actions: [
          IconButton(
            icon: const Icon(Icons.privacy_tip_outlined, color: AppTheme.accentBlue),
            tooltip: 'Request Permissions',
            onPressed: _requestPermissions,
          ),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // ── Privacy Disclaimer ─────────────────────────────────
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppTheme.surfaceDark,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: AppTheme.cardBorder, width: 1.2),
                ),
                child: const Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.info_outline_rounded, color: AppTheme.accentBlue, size: 20),
                    SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        "Your phone's OS will show a green or orange dot indicator at the top of the screen when recording. This is a system security feature and cannot be hidden.",
                        style: TextStyle(color: AppTheme.textSecondary, fontSize: 12, height: 1.4),
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 24),

              if (_isLoadingVault)
                _buildSkeletonLoader()
              else if (combinedItems.isEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 20),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: const Color(0xFF1E1E1E),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Column(
                    children: const [
                      Icon(Icons.lock_outline_rounded, size: 48, color: Colors.white54),
                      SizedBox(height: 12),
                      Text(
                        'No Recorded Evidence',
                        style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
                      ),
                      SizedBox(height: 6),
                      Text(
                        'Trigger 3 rapid taps on your SOS widget to securely capture proof.',
                        style: TextStyle(color: Colors.white60, fontSize: 13),
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                )
              else
                ...grouped.entries.map((entry) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 24, bottom: 12),
                        child: Text(
                          entry.key,
                          style: const TextStyle(
                            color: Color(0xFF6D9BF0),
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 1.2,
                          ),
                        ),
                      ),
                      ...entry.value.map((item) => _buildEvidenceCard(item)),
                    ],
                  );
                }),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSkeletonLoader() {
    return Column(
      children: List.generate(4, (index) {
        return Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: const Color(0xFF1E1E1E),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            children: [
              Container(width: 40, height: 40, decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0xFF2A2A2A))),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(width: 120, height: 16, decoration: BoxDecoration(color: const Color(0xFF2A2A2A), borderRadius: BorderRadius.circular(4))),
                    const SizedBox(height: 8),
                    Container(width: 80, height: 12, decoration: BoxDecoration(color: const Color(0xFF2A2A2A), borderRadius: BorderRadius.circular(4))),
                  ],
                ),
              ),
              Container(width: 40, height: 24, decoration: BoxDecoration(color: const Color(0xFF2A2A2A), borderRadius: BorderRadius.circular(12))),
            ],
          ),
        );
      }),
    );
  }

  Widget _buildEvidenceCard(EvidenceItem item) {
    String typeLabel = 'Video + Audio';
    IconData typeIcon = Icons.videocam;
    Color badgeColor = const Color(0xFFF59E0B); // Amber

    if (item.type == 'audio') {
      typeLabel = 'Audio Recording';
      typeIcon = Icons.mic_rounded;
      badgeColor = const Color(0xFF8B5CF6); // Purple
    } else if (item.type == 'video') {
      typeLabel = 'Video Only';
      typeIcon = Icons.videocam_outlined;
    }

    String displayTime = item.timestamp;
    try {
      final dt = DateTime.parse(item.timestamp).toUtc().add(const Duration(hours: 5, minutes: 30));
      int h = dt.hour;
      String m = dt.minute.toString().padLeft(2, '0');
      String period = h >= 12 ? 'pm' : 'am';
      if (h == 0) h = 12;
      else if (h > 12) h -= 12;
      displayTime = '$h:$m $period';
    } catch (_) {}

    final bool isOwner = item.userId == SupabaseService.client.auth.currentUser?.id;

    return AppBounce(
      scaleFactor: 0.98,
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        decoration: BoxDecoration(
          color: AppTheme.surfaceDark,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppTheme.cardBorder, width: 1.2),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.2),
              blurRadius: 8,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () => _playItem(item),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                children: [
                  Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: badgeColor.withValues(alpha: 0.15),
                        ),
                        child: Icon(typeIcon, color: badgeColor, size: 20),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              typeLabel,
                              style: const TextStyle(color: AppTheme.textPrimary, fontWeight: FontWeight.bold, fontSize: 15),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '$displayTime • ${item.formattedSize}',
                              style: const TextStyle(color: AppTheme.textSecondary, fontSize: 13),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: AppTheme.primaryDark,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: AppTheme.cardBorder, width: 1.0),
                        ),
                        child: Text(
                          item.formattedDuration,
                          style: const TextStyle(color: AppTheme.textSecondary, fontWeight: FontWeight.bold, fontSize: 12),
                        ),
                      ),
                    ],
                  ),
                  if (isOwner) ...[
                    const SizedBox(height: 12),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        AppBounce(
                          scaleFactor: 0.88,
                          onTap: () => _exportItem(item),
                          child: const Icon(Icons.download_rounded, color: AppTheme.accentBlue, size: 22),
                        ),
                        const SizedBox(width: 24),
                        AppBounce(
                          scaleFactor: 0.88,
                          onTap: () => _deleteItem(item),
                          child: const Icon(Icons.delete_outline, color: AppTheme.emergencyRed, size: 22),
                        ),
                      ],
                    ),
                  ]
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _AudioPlayerBottomSheet extends StatefulWidget {
  final EvidenceItem item;
  const _AudioPlayerBottomSheet({required this.item});

  @override
  State<_AudioPlayerBottomSheet> createState() => _AudioPlayerBottomSheetState();
}

class _AudioPlayerBottomSheetState extends State<_AudioPlayerBottomSheet> {
  final AudioPlayer _player = AudioPlayer();
  Duration _duration = Duration.zero;
  Duration _position = Duration.zero;
  bool _isPlaying = false;

  @override
  void initState() {
    super.initState();
    _player.onDurationChanged.listen((d) {
      if (mounted) setState(() => _duration = d);
    });
    _player.onPositionChanged.listen((p) {
      if (mounted) setState(() => _position = p);
    });
    _player.onPlayerStateChanged.listen((state) {
      if (mounted) setState(() => _isPlaying = state == PlayerState.playing);
    });
    
    if (widget.item.filePath.startsWith('http')) {
      _player.play(UrlSource(widget.item.filePath));
    } else {
      _player.play(DeviceFileSource(widget.item.filePath));
    }
  }

  @override
  void dispose() {
    _player.dispose();
    super.dispose();
  }

  String _formatDur(Duration d) {
    final mins = d.inMinutes;
    final secs = d.inSeconds % 60;
    return '${mins.toString()}:${secs.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 40),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 44,
            height: 5,
            decoration: BoxDecoration(color: const Color(0xFF334155), borderRadius: BorderRadius.circular(4)),
          ),
          const SizedBox(height: 24),
          const Icon(Icons.graphic_eq_rounded, color: Color(0xFF8B5CF6), size: 54),
          const SizedBox(height: 16),
          const Text('Playing Audio Evidence', style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 4),
          Text(widget.item.filePath.split('/').last, style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 12, fontFamily: 'monospace')),
          const SizedBox(height: 24),
          Slider(
            value: _position.inSeconds.toDouble(),
            min: 0,
            max: _duration.inSeconds.toDouble() > 0 ? _duration.inSeconds.toDouble() : 1,
            activeColor: const Color(0xFF8B5CF6),
            inactiveColor: const Color(0xFF334155),
            onChanged: (val) {
              _player.seek(Duration(seconds: val.toInt()));
            },
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(_formatDur(_position), style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 12)),
              Text(_formatDur(_duration), style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 12)),
            ],
          ),
          const SizedBox(height: 16),
          CircleAvatar(
            radius: 32,
            backgroundColor: const Color(0xFF8B5CF6),
            child: IconButton(
              icon: Icon(_isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded, color: Colors.white, size: 36),
              onPressed: () {
                if (_isPlaying) {
                  _player.pause();
                } else {
                  if (widget.item.filePath.startsWith('http')) {
                    _player.play(UrlSource(widget.item.filePath));
                  } else {
                    _player.play(DeviceFileSource(widget.item.filePath));
                  }
                }
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _VideoPlayerDialog extends StatefulWidget {
  final String filePath;
  final EvidenceItem? item;
  const _VideoPlayerDialog({required this.filePath, this.item});

  @override
  State<_VideoPlayerDialog> createState() => _VideoPlayerDialogState();
}

class _VideoPlayerDialogState extends State<_VideoPlayerDialog> {
  late VideoPlayerController _controller;
  bool _isInitialized = false;

  @override
  void initState() {
    super.initState();
    
    if (widget.filePath.startsWith('http')) {
      _controller = VideoPlayerController.networkUrl(Uri.parse(widget.filePath));
    } else {
      _controller = VideoPlayerController.file(File(widget.filePath));
    }
    
    _controller.initialize().then((_) {
        if (mounted) {
          setState(() {
            _isInitialized = true;
          });
          _controller.play();
        }
      });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: const Color(0xFF0F172A),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: Color(0xFF334155))),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('Recorded Video Evidence', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16)),
                IconButton(icon: const Icon(Icons.close, color: Color(0xFF94A3B8)), onPressed: () => Navigator.of(context).pop()),
              ],
            ),
            const SizedBox(height: 12),
            if (_isInitialized)
              AspectRatio(
                aspectRatio: _controller.value.aspectRatio,
                child: Stack(
                  alignment: Alignment.bottomCenter,
                  children: [
                    VideoPlayer(_controller),
                    VideoProgressIndicator(_controller, allowScrubbing: true, colors: const VideoProgressColors(playedColor: Color(0xFFEF4444))),
                    Center(
                      child: IconButton(
                        icon: Icon(_controller.value.isPlaying ? Icons.pause_circle_filled : Icons.play_circle_fill, size: 50, color: Colors.white.withValues(alpha: 0.8)),
                        onPressed: () => setState(() => _controller.value.isPlaying ? _controller.pause() : _controller.play()),
                      ),
                    ),
                  ],
                ),
              )
            else
              const SizedBox(height: 250, child: Center(child: CircularProgressIndicator(color: Color(0xFF3B82F6)))),
            const SizedBox(height: 16),
            Text('File: ${widget.filePath.split('/').last}', style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 11, fontFamily: 'monospace')),
          ],
        ),
      ),
    );
  }
}
