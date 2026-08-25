import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:camera/camera.dart';
import 'package:flutter_background_service/flutter_background_service.dart';
import 'package:home_widget/home_widget.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:record/record.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../main.dart';
import '../core/services/supabase_service.dart';
import '../features/sos/data/models/evidence_item.dart';

@pragma('vm:entry-point')
void onStartForegroundService(ServiceInstance service) async {
  if (service is AndroidServiceInstance) {
    service.on('stopService').listen((event) {
      service.stopSelf();
    });
  }
}

class EvidenceRecorderService extends ChangeNotifier {
  static final EvidenceRecorderService _instance = EvidenceRecorderService._internal();
  factory EvidenceRecorderService() => _instance;
  EvidenceRecorderService._internal();

  String status = "Idle";
  int currentTapCount = 0;
  String lastTapTime = "None";
  String? lastRecordedFilePath;
  int rapidTapCount = 0;

  // Preferences
  String recordingMode = "both"; // 'mic_only', 'camera_only', 'both'
  int recordingDuration = 30; // 15, 30, 60

  // Evidence Vault Log
  List<EvidenceItem> evidenceHistory = [];

  CameraController? _cameraController;
  AudioRecorder? _audioRecorder;
  String? _currentAudioRecordingPath;
  DateTime? _recordingStartTime;
  bool _isAudioRecordingActive = false;
  bool _isStarting = false;

  Timer? _pollingTimer;
  Timer? _recordingTimer;
  final List<DateTime> _recentTaps = [];
  int _lastSeenTapCount = -1;
  int _lastHandledRapidTriggerMs = 0;

  Future<void> initialize() async {
    await _loadPreferences();
    await _loadEvidenceIndex();
    _startMonitoring();
  }

  Future<void> _loadPreferences() async {
    final prefs = await SharedPreferences.getInstance();
    recordingMode = prefs.getString('recording_mode') ?? 'both';
    recordingDuration = prefs.getInt('recording_duration') ?? 30;
    notifyListeners();
  }

  Future<void> setRecordingMode(String mode) async {
    recordingMode = mode;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('recording_mode', mode);
    notifyListeners();
  }

  Future<void> setRecordingDuration(int seconds) async {
    recordingDuration = seconds;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('recording_duration', seconds);
    notifyListeners();
  }

  Future<Directory> _getEvidenceDirectory() async {
    final appDir = await getApplicationDocumentsDirectory();
    final evidenceDir = Directory('${appDir.path}/evidence');
    if (!await evidenceDir.exists()) {
      await evidenceDir.create(recursive: true);
    }
    return evidenceDir;
  }

  Future<File> _getIndexFile() async {
    final dir = await _getEvidenceDirectory();
    return File('${dir.path}/evidence_index.json');
  }

  Future<void> _loadEvidenceIndex() async {
    try {
      final file = await _getIndexFile();
      if (await file.exists()) {
        final jsonStr = await file.readAsString();
        final List<dynamic> jsonList = jsonDecode(jsonStr) as List<dynamic>;
        evidenceHistory = jsonList
            .map((json) => EvidenceItem.fromJson(json as Map<String, dynamic>))
            .toList();
        evidenceHistory.sort((a, b) => b.timestamp.compareTo(a.timestamp));
        if (evidenceHistory.isNotEmpty) {
          lastRecordedFilePath = evidenceHistory.first.filePath;
        }
      }
    } catch (e) {
      debugPrint('Error loading evidence index: $e');
    }
    notifyListeners();
  }

  Future<void> _saveEvidenceIndex() async {
    try {
      final file = await _getIndexFile();
      final jsonList = evidenceHistory.map((item) => item.toJson()).toList();
      await file.writeAsString(jsonEncode(jsonList));
      if (evidenceHistory.isNotEmpty) {
        lastRecordedFilePath = evidenceHistory.first.filePath;
      }
    } catch (e) {
      debugPrint('Error saving evidence index: $e');
    }
    notifyListeners();
  }

  void _startMonitoring() {
    _pollingTimer?.cancel();
    _pollingTimer = Timer.periodic(const Duration(milliseconds: 500), (_) => _checkWidgetData());
  }

  Future<void> _checkWidgetData() async {
    try {
      final count = await HomeWidget.getWidgetData<int>('sos_tap_count', defaultValue: 0) ?? 0;
      final lastTime = await HomeWidget.getWidgetData<String>('last_trigger_time', defaultValue: 'None') ?? 'None';
      final nativeRapidCount = await HomeWidget.getWidgetData<int>('sos_rapid_tap_count', defaultValue: 0) ?? 0;
      final lastTapMs = await HomeWidget.getWidgetData<int>('last_tap_timestamp_ms', defaultValue: 0) ?? 0;
      
      bool needsNotify = false;

      if (_lastSeenTapCount != -1 && count != _lastSeenTapCount) {
        _lastSeenTapCount = count;
        currentTapCount = count;
        lastTapTime = _formatTimestamp(lastTime);
        needsNotify = true;
        _registerTapInDart(DateTime.now());
      } else if (_lastSeenTapCount == -1) {
        _lastSeenTapCount = count;
        currentTapCount = count;
        lastTapTime = _formatTimestamp(lastTime);
        
        // BUG FIX (Ghost Background Recording on App Boot):
        // Previously, `_lastHandledRapidTriggerMs` initialized to 0. When the app booted,
        // if the Android Home Widget had old, stale data (e.g. `rapidTapCount = 3`), the service 
        // would instantly see that `lastTapMs` != 0 and automatically trigger a brand new 
        // background recording on launch! To fix this, we ensure that on the very first poll 
        // (`_lastSeenTapCount == -1`), we initialize our handled timestamp to match the widget's 
        // current timestamp, effectively ignoring the old event.
        _lastHandledRapidTriggerMs = lastTapMs; 
        needsNotify = true;
      }

      rapidTapCount = nativeRapidCount > _recentTaps.length ? nativeRapidCount : _recentTaps.length;

      // Check if native widget detected 3 taps within 3 seconds
      if (nativeRapidCount >= 3 && lastTapMs != _lastHandledRapidTriggerMs) {
        _lastHandledRapidTriggerMs = lastTapMs;
        if (status != "RECORDING IN BACKGROUND (SILENT)") {
          await startSilentRecording();
          needsNotify = true;
        }
      }

      if (needsNotify) {
        notifyListeners();
      }
    } catch (e) {
      debugPrint('Error polling widget data in EvidenceRecorderService: $e');
    }
  }

  String _formatTimestamp(String raw) {
    if (raw == 'None' || raw.isEmpty) return 'None';
    try {
      return DateTime.parse(raw).toLocal().toString().substring(0, 19);
    } catch (_) {
      return raw;
    }
  }

  void simulateTap() {
    currentTapCount++;
    lastTapTime = DateTime.now().toLocal().toString().substring(0, 19);
    _registerTapInDart(DateTime.now());
    notifyListeners();
  }

  void _registerTapInDart(DateTime timestamp) {
    _recentTaps.add(timestamp);
    _recentTaps.removeWhere((t) => timestamp.difference(t).inMilliseconds > 3000);
    rapidTapCount = _recentTaps.length;
    if (_recentTaps.length >= 3) {
      _recentTaps.clear();
      rapidTapCount = 3;
      if (status != "RECORDING IN BACKGROUND (SILENT)") {
        startSilentRecording();
      }
    }
  }

  Future<bool> checkAndRequestPermissions() async {
    final statuses = await [Permission.camera, Permission.microphone].request();
    final cameraGranted = statuses[Permission.camera]?.isGranted ?? false;
    final micGranted = statuses[Permission.microphone]?.isGranted ?? false;

    final isGranted = (recordingMode == 'mic_only') ? micGranted : (cameraGranted && micGranted);
    if (!isGranted) {
      rootScaffoldMessengerKey.currentState?.showSnackBar(
        const SnackBar(
          content: Text("Camera and Microphone permissions are required for evidence recording"),
          backgroundColor: Color(0xFFEF4444),
          behavior: SnackBarBehavior.floating,
          duration: Duration(seconds: 4),
        ),
      );
    }
    return isGranted;
  }

  Future<void> startSilentRecording() async {
    if (status == "RECORDING IN BACKGROUND (SILENT)" || _isStarting) return;
    _isStarting = true;

    final hasPerms = await checkAndRequestPermissions();
    if (!hasPerms) {
      debugPrint("Required permissions denied for silent recording mode: $recordingMode.");
      _isStarting = false;
      return;
    }

    _recordingStartTime = DateTime.now();

    try {
      // Start discrete Android Foreground Service via pre-created high importance channel
      final service = FlutterBackgroundService();
      await service.configure(
        androidConfiguration: AndroidConfiguration(
          onStart: onStartForegroundService,
          autoStart: false,
          isForegroundMode: true,
          notificationChannelId: 'sos_evidence_channel',
          initialNotificationTitle: 'SafeCircle Security',
          initialNotificationContent: 'Recording started',
          foregroundServiceTypes: recordingMode == 'mic_only'
              ? [AndroidForegroundType.microphone]
              : [AndroidForegroundType.camera, AndroidForegroundType.microphone],
        ),
        iosConfiguration: IosConfiguration(autoStart: false, onForeground: onStartForegroundService),
      );
      await service.startService();
    } catch (e) {
      debugPrint("Foreground service configuration note: $e");
    }

    if (recordingMode == 'mic_only') {
      await _startAudioOnlyRecording();
    } else {
      // Try silent video capture (with audio if mode is 'both')
      try {
        final cameras = await availableCameras();
        if (cameras.isEmpty) {
          debugPrint("No cameras found. Executing automatic fallback to audio capture.");
          await _startAudioOnlyRecording();
        } else {
          final backCamera = cameras.firstWhere(
            (c) => c.lensDirection == CameraLensDirection.back,
            orElse: () => cameras.first,
          );

          _cameraController = CameraController(
            backCamera,
            ResolutionPreset.medium,
            enableAudio: (recordingMode == 'both'),
          );
          await _cameraController!.initialize();
          await _cameraController!.startVideoRecording();
          _isAudioRecordingActive = false;
        }
      } on CameraException catch (e) {
        debugPrint("Xiaomi MIUI/HyperOS CameraException during background recording ($e). Seamlessly falling back to audio capture!");
        try { await _cameraController?.dispose(); } catch (_) {}
        _cameraController = null;
        await Future.delayed(const Duration(milliseconds: 600));
        await _startAudioOnlyRecording();
      } catch (e) {
        debugPrint("Camera silent recording failed ($e). Seamlessly falling back to mic_only audio recording!");
        try { await _cameraController?.dispose(); } catch (_) {}
        _cameraController = null;
        await Future.delayed(const Duration(milliseconds: 600));
        await _startAudioOnlyRecording();
      }
    }
      
    status = "RECORDING IN BACKGROUND (SILENT)";
    _isStarting = false;
    notifyListeners();

    _recordingTimer?.cancel();
    _recordingTimer = Timer(Duration(seconds: recordingDuration), () async {
      await stopSilentRecording();
    });
  }

  Future<void> _startAudioOnlyRecording() async {
    try {
      if (_audioRecorder != null) {
        await _audioRecorder!.dispose();
        _audioRecorder = null;
      }
      final dir = await _getEvidenceDirectory();
      final timestamp = DateTime.now().toIso8601String().replaceAll(':', '-').split('.').first;
      _currentAudioRecordingPath = '${dir.path}/audio_$timestamp.m4a';

      _audioRecorder = AudioRecorder();
      if (await _audioRecorder!.hasPermission()) {
        await _audioRecorder!.start(
          const RecordConfig(encoder: AudioEncoder.aacLc, numChannels: 1),
          path: _currentAudioRecordingPath!,
        );
        _isAudioRecordingActive = true;
      }
    } catch (e) {
      debugPrint("Error initializing audio recording fallback: $e");
    }
  }

  Future<void> stopSilentRecording() async {
    if (_isStarting) {
      await Future.delayed(const Duration(milliseconds: 800));
    }
    _recordingTimer?.cancel();
    _recordingTimer = null;
    final now = DateTime.now();
    final duration = _recordingStartTime != null ? now.difference(_recordingStartTime!).inSeconds : recordingDuration;

    final dir = await _getEvidenceDirectory();
    final timestampStr = now.toIso8601String().replaceAll(':', '-').split('.').first;

    if (_cameraController != null && _cameraController!.value.isRecordingVideo) {
      try {
        final file = await _cameraController!.stopVideoRecording();
        await _cameraController!.dispose();
        _cameraController = null;

        final savedPath = '${dir.path}/video_$timestampStr.mp4';
        await File(file.path).copy(savedPath);
        final fileSize = await File(savedPath).length();

        final item = EvidenceItem(
          id: timestampStr,
          filePath: savedPath,
          type: recordingMode == 'camera_only' ? 'video' : 'both',
          timestamp: now.toIso8601String(),
          durationSeconds: duration > 0 ? duration : recordingDuration,
          fileSizeBytes: fileSize,
          userId: SupabaseService.client.auth.currentUser?.id ?? '',
        );

        evidenceHistory.insert(0, item);
        await _saveEvidenceIndex();
        await _pushToSupabase(item);
        status = "RECORDING SAVED";
      } catch (e) {
        debugPrint("Error saving silent video recording: $e");
        status = "Idle";
      }
    } else if (_isAudioRecordingActive && _audioRecorder != null) {
      try {
        final savedPath = await _audioRecorder!.stop();
        await _audioRecorder!.dispose();
        _audioRecorder = null;
        _isAudioRecordingActive = false;

        final targetPath = savedPath ?? _currentAudioRecordingPath;
        if (targetPath != null && File(targetPath).existsSync()) {
          final fileSize = await File(targetPath).length();
          final item = EvidenceItem(
            id: timestampStr,
            filePath: targetPath,
            type: 'audio',
            timestamp: now.toIso8601String(),
            durationSeconds: duration > 0 ? duration : recordingDuration,
            fileSizeBytes: fileSize,
            userId: SupabaseService.client.auth.currentUser?.id ?? '',
          );
          evidenceHistory.insert(0, item);
          await _saveEvidenceIndex();
          await _pushToSupabase(item);
          status = "RECORDING SAVED";
        } else {
          status = "Idle";
        }
      } catch (e) {
        debugPrint("Error saving silent audio recording: $e");
        status = "Idle";
      }
    } else if (status == "RECORDING IN BACKGROUND (SILENT)") {
      status = "Idle";
    }

    try {
      FlutterBackgroundService().invoke('stopService');
    } catch (_) {}

    notifyListeners();
  }

  Future<void> _pushToSupabase(EvidenceItem item) async {
    try {
      final userId = SupabaseService.client.auth.currentUser?.id;
      final prefs = await SharedPreferences.getInstance();
      final circleId = prefs.getString('active_circle_id');
      if (userId == null || circleId == null) return;

      final sosEventId = await HomeWidget.getWidgetData<String>('last_sos_event_id');

      await SupabaseService.client.from('evidence_recordings').insert({
        'user_id': userId,
        'circle_id': circleId,
        if (sosEventId != null) 'sos_event_id': sosEventId,
        'file_url': item.filePath, // Use local path since no bucket setup specified
        'duration_seconds': item.durationSeconds,
        'size_bytes': item.fileSizeBytes,
        'recorded_at': item.timestamp,
      });
    } catch (e) {
      debugPrint("Error pushing evidence to Supabase: $e");
    }
  }

  Future<void> deleteRecording(String id) async {
    try {
      final idx = evidenceHistory.indexWhere((item) => item.id == id);
      if (idx != -1) {
        final item = evidenceHistory[idx];
        final file = File(item.filePath);
        if (await file.exists()) {
          await file.delete();
        }
        evidenceHistory.removeAt(idx);
        await _saveEvidenceIndex();
      }
    } catch (e) {
      debugPrint("Error deleting recording: $e");
    }
  }

  Future<String?> exportToDownloads(EvidenceItem item) async {
    try {
      final file = File(item.filePath);
      if (!await file.exists()) return null;

      final downloadDir = Directory('/storage/emulated/0/Download/SafeCircle');
      if (!await downloadDir.exists()) {
        await downloadDir.create(recursive: true);
      }
      final fileName = item.filePath.split('/').last;
      final exportPath = '${downloadDir.path}/$fileName';
      await file.copy(exportPath);
      return exportPath;
    } catch (e) {
      debugPrint("Error exporting to downloads: $e");
      return null;
    }
  }

  @override
  void dispose() {
    _pollingTimer?.cancel();
    _recordingTimer?.cancel();
    _cameraController?.dispose();
    _audioRecorder?.dispose();
    super.dispose();
  }
}
