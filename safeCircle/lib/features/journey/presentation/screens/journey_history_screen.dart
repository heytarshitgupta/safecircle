import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:intl/intl.dart';
import '../../../family_circle/presentation/controllers/family_circle_controller.dart';
import '../../data/journey_history_repository.dart';
import '../../services/safe_transit_ai_service.dart';
import '../../../../shared/models/user_profile.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../shared/widgets/app_bounce.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Design tokens (Aligned with AppTheme Slate System)
// ─────────────────────────────────────────────────────────────────────────────
const _bgDeep       = AppTheme.primaryDark;
const _bgCard       = AppTheme.surfaceDark;
const _accent       = AppTheme.accentBlue;
const _accentGreen  = AppTheme.safeGreen;
const _accentRed    = AppTheme.emergencyRed;
const _accentAmber  = AppTheme.warningAmber;
const _textPrimary  = AppTheme.textPrimary;
const _textSecondary = AppTheme.textSecondary;
const _textMuted    = AppTheme.textMuted;

// Per-journey polyline colours (warm, distinct, map-safe)
const _journeyColours = [
  Color(0xFFF59E0B), // amber
  Color(0xFFEC4899), // pink
  Color(0xFF8B5CF6), // violet
  Color(0xFF14B8A6), // teal
];

// ─────────────────────────────────────────────────────────────────────────────
// Route segment model — a gap > 10 min between pings = new segment
// ─────────────────────────────────────────────────────────────────────────────
class _RouteSegment {
  final int journeyIndex; // -1 = unassigned walk, ≥0 = known journey
  final List<LocationPing> pings;
  final Color color;
  _RouteSegment({required this.journeyIndex, required this.pings, required this.color});
  List<LatLng> get path => pings.map((p) => p.latLng).toList();
}

// ─────────────────────────────────────────────────────────────────────────────
// Screen
// ─────────────────────────────────────────────────────────────────────────────
class JourneyHistoryScreen extends ConsumerStatefulWidget {
  const JourneyHistoryScreen({super.key});
  @override
  ConsumerState<JourneyHistoryScreen> createState() => _JourneyHistoryScreenState();
}

class _JourneyHistoryScreenState extends ConsumerState<JourneyHistoryScreen> {
  // ── Core state ─────────────────────────────────────────────────────────────
  DateTime _selectedDate = DateTime.now();
  UserProfile? _selectedMember;
  GoogleMapController? _mapController;

  List<LocationPing> _pings = [];
  List<DayJourneySummary> _journeys = [];
  DayStats? _stats;
  bool _isLoading = false;
  String? _errorMessage;

  // ── Derived ────────────────────────────────────────────────────────────────
  List<_RouteSegment> _segments = [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _initFirstMember());
  }

  @override
  void dispose() {
    _mapController?.dispose();
    super.dispose();
  }

  // ── Init ──────────────────────────────────────────────────────────────────

  void _initFirstMember() {
    final familyState = ref.read(familyCircleControllerProvider).value;
    if (familyState is FamilyCircleInCircle && familyState.members.isNotEmpty) {
      setState(() => _selectedMember = familyState.members.first);
      _fetchData();
    }
  }

  // ── Data fetch ────────────────────────────────────────────────────────────

  Future<void> _fetchData() async {
    final familyState = ref.read(familyCircleControllerProvider).value;
    if (_selectedMember == null || familyState is! FamilyCircleInCircle) return;

    setState(() {
      _isLoading = true;
      _errorMessage = null;
      _pings = [];
      _journeys = [];
      _stats = null;
      _segments = [];
    });

    try {
      final repo = ref.read(journeyHistoryRepositoryProvider);
      final circleId = familyState.circle.id;
      final userId = _selectedMember!.id;

      final pings = await repo.fetchDayPings(userId, circleId, _selectedDate);
      final journeys = await repo.fetchDayJourneys(userId, circleId, _selectedDate, pings);
      final stats = repo.computeDayStats(pings, journeys.length);

      setState(() {
        _pings = pings;
        _journeys = journeys;
        _stats = stats;
        _segments = _buildSegments(pings, journeys);
      });

      _fitMapToPings(pings);
    } catch (e) {
      setState(() => _errorMessage = 'Failed to load data: $e');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _changeDate(int days) {
    setState(() => _selectedDate = _selectedDate.add(Duration(days: days)));
    _fetchData();
  }

  // ── Segment builder ───────────────────────────────────────────────────────
  // Splits chronological pings into distinct segments:
  //   1. First, assign each ping to its journey (via activeJourneyId).
  //   2. Pings with no journey assigned form separate "walk" segments where
  //      gaps > 10 min between consecutive pings force a new segment.

  List<_RouteSegment> _buildSegments(List<LocationPing> pings, List<DayJourneySummary> journeys) {
    if (pings.isEmpty) return [];

    // Build a journeyId → index map for colour lookup
    final journeyIdxMap = <String, int>{};
    for (int i = 0; i < journeys.length; i++) {
      journeyIdxMap[journeys[i].journeyId] = i;
    }

    const gapThreshold = Duration(minutes: 10);
    final segments = <_RouteSegment>[];
    var currentPings = <LocationPing>[];
    int? currentJourneyIdx;

    for (final ping in pings) {
      final pingJourneyIdx = ping.activeJourneyId != null
          ? journeyIdxMap[ping.activeJourneyId]
          : null;

      // Force new segment if:
      //   a) journey context changes
      //   b) there's a gap > 10 min (likely different trip / came home)
      bool startNew = false;
      if (currentPings.isNotEmpty) {
        final gap = ping.recordedAt.difference(currentPings.last.recordedAt);
        if (gap > gapThreshold) startNew = true;
        if (pingJourneyIdx != currentJourneyIdx) startNew = true;
      }

      if (startNew && currentPings.isNotEmpty) {
        segments.add(_RouteSegment(
          journeyIndex: currentJourneyIdx ?? -1,
          pings: List.unmodifiable(currentPings),
          color: currentJourneyIdx != null
              ? _journeyColours[currentJourneyIdx % _journeyColours.length]
              : _accent.withValues(alpha: 0.5),
        ));
        currentPings = [];
      }

      currentPings.add(ping);
      currentJourneyIdx = pingJourneyIdx;
    }

    if (currentPings.isNotEmpty) {
      segments.add(_RouteSegment(
        journeyIndex: currentJourneyIdx ?? -1,
        pings: List.unmodifiable(currentPings),
        color: currentJourneyIdx != null
            ? _journeyColours[currentJourneyIdx % _journeyColours.length]
            : _accent.withValues(alpha: 0.5),
      ));
    }

    return segments;
  }

  // ── Map helpers ───────────────────────────────────────────────────────────

  void _fitMapToPings(List<LocationPing> pings) {
    if (pings.isEmpty || _mapController == null) return;
    final bounds = _boundsFrom(pings.map((p) => p.latLng).toList());
    if (bounds != null) {
      Future.delayed(const Duration(milliseconds: 200), () {
        _mapController?.animateCamera(CameraUpdate.newLatLngBounds(bounds, 64));
      });
    }
  }

  LatLngBounds? _boundsFrom(List<LatLng> list) {
    if (list.isEmpty) return null;
    double minLat = list.first.latitude, maxLat = list.first.latitude;
    double minLng = list.first.longitude, maxLng = list.first.longitude;
    for (final p in list) {
      if (p.latitude < minLat) minLat = p.latitude;
      if (p.latitude > maxLat) maxLat = p.latitude;
      if (p.longitude < minLng) minLng = p.longitude;
      if (p.longitude > maxLng) maxLng = p.longitude;
    }
    if (minLat == maxLat && minLng == maxLng) {
      return LatLngBounds(
        northeast: LatLng(maxLat + 0.001, maxLng + 0.001),
        southwest: LatLng(minLat - 0.001, minLng - 0.001),
      );
    }
    return LatLngBounds(
      northeast: LatLng(maxLat, maxLng),
      southwest: LatLng(minLat, minLng),
    );
  }

  // ── Format helpers ────────────────────────────────────────────────────────

  String _formatDuration(Duration d) {
    if (d.inHours >= 1) return '${d.inHours}h ${d.inMinutes.remainder(60)}m';
    if (d.inMinutes >= 1) return '${d.inMinutes}m';
    return '< 1m';
  }

  String _formatDist(double meters) {
    if (meters >= 1000) return '${(meters / 1000).toStringAsFixed(1)} km';
    return '${meters.toStringAsFixed(0)} m';
  }

  bool get _isTodaySelected {
    final now = DateTime.now();
    return _selectedDate.year == now.year &&
        _selectedDate.month == now.month &&
        _selectedDate.day == now.day;
  }

  // ── Route detail bottom sheet ─────────────────────────────────────────────

  void _showRouteDetail() {
    if (_pings.isEmpty) return;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _RouteDetailSheet(
        pings: _pings,
        segments: _segments,
        journeys: _journeys,
        formatDist: _formatDist,
        onPingSelected: (ping) {
          _mapController?.animateCamera(
            CameraUpdate.newCameraPosition(
              CameraPosition(target: ping.latLng, zoom: 16),
            ),
          );
          Navigator.pop(context);
        },
      ),
    );
  }

  // ── Build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final familyState = ref.watch(familyCircleControllerProvider).value;
    final members = familyState is FamilyCircleInCircle
        ? familyState.members
        : <UserProfile>[];

    return Scaffold(
      backgroundColor: _bgDeep,
      appBar: _buildAppBar(),
      body: CustomScrollView(
        slivers: [
          // ① Member selector (circular avatars, fixed overflow)
          SliverToBoxAdapter(child: _buildMemberCarousel(members)),

          // ② Date bar
          SliverToBoxAdapter(child: _buildDateBar()),

          // ③ PRIMARY: Route map — large, hero section
          SliverToBoxAdapter(child: _buildRouteMapHero()),

          // ④ Route breakdown (one row per segment)
          if (_segments.isNotEmpty)
            SliverToBoxAdapter(child: _buildRouteBreakdown()),

          // ⑤ SECONDARY: Stats card — subordinate below the map
          if (_stats != null && _pings.isNotEmpty)
            SliverToBoxAdapter(child: _buildStatsCard()),

          // ⑥ Journey cards
          if (_journeys.isNotEmpty) ...[
            SliverToBoxAdapter(child: _sectionHeader('Journeys', Icons.flag_rounded, _accent)),
            SliverList(
              delegate: SliverChildBuilderDelegate(
                (ctx, i) => _buildJourneyCard(_journeys[i], i),
                childCount: _journeys.length,
              ),
            ),
          ],

          // ⑦ Empty / error
          if (!_isLoading && _pings.isEmpty && _errorMessage == null)
            SliverFillRemaining(hasScrollBody: false, child: _buildEmptyState()),
          if (_errorMessage != null)
            SliverFillRemaining(hasScrollBody: false, child: _buildErrorState()),

          const SliverToBoxAdapter(child: SizedBox(height: 40)),
        ],
      ),
    );
  }

  // ── AppBar ────────────────────────────────────────────────────────────────

  PreferredSizeWidget _buildAppBar() {
    return AppBar(
      backgroundColor: _bgDeep,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      leading: IconButton(
        icon: const Icon(Icons.arrow_back_ios_new_rounded,
            color: _textPrimary, size: 20),
        onPressed: () => Navigator.pop(context),
      ),
      title: const Text(
        'Journey History',
        style: TextStyle(color: _textPrimary, fontWeight: FontWeight.w700, fontSize: 18),
      ),
      bottom: PreferredSize(
        preferredSize: const Size.fromHeight(1),
        child: Container(height: 1, color: Colors.white.withValues(alpha: 0.06)),
      ),
    );
  }

  // ── ① Member carousel — overflow fix ─────────────────────────────────────
  // Root cause of the 3px overflow:
  //   • SizedBox(height: 76) containing a Column with:
  //       AnimatedContainer(padding: 2.5) + CircleAvatar(radius: 24) = 2*24 + 2*2.5 + 2*2.5 = 58px
  //       SizedBox(height: 5)
  //       Text(fontSize: 11) ≈ 15px line height
  //     Total ≈ 78px > 76px → 2–3px overflow
  //
  // Fix: reduce CircleAvatar radius to 22 (diameter = 44px) so total ≈ 74px.
  // Additionally, don't fix the outer Container height at all — let it size
  // itself with mainAxisSize: MainAxisSize.min so no fixed constraint
  // can create overflow on any screen.

  Widget _buildMemberCarousel(List<UserProfile> members) {
    return Container(
      color: _bgDeep,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            'WHOSE DAY?',
            style: TextStyle(
              color: _textMuted,
              fontSize: 10,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.4,
            ),
          ),
          const SizedBox(height: 10),
          // ── No fixed height here — let content size itself ──────────────
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (int i = 0; i < members.length; i++)
                  _buildMemberAvatar(members[i], i),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMemberAvatar(UserProfile member, int index) {
    final isSelected = member.id == _selectedMember?.id;
    final initials = member.fullName.trim().isNotEmpty
        ? member.fullName.trim()[0].toUpperCase()
        : '?';
    final firstName = member.fullName.split(' ').first;

    return AppBounce(
      scaleFactor: 0.93,
      onTap: () {
        setState(() => _selectedMember = member);
        _fetchData();
      },
      child: Container(
        width: 60,
        margin: const EdgeInsets.only(right: 14),
        child: Column(
          mainAxisSize: MainAxisSize.min, // ← avoids fixed-height overflow
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: isSelected ? _accent : Colors.transparent,
                  width: 2.5,
                ),
              ),
              // ── radius 22 instead of 24 ── total diameter = 44 + 2×2 + 2×2.5 = 53px
              child: CircleAvatar(
                radius: 22,
                backgroundColor:
                    isSelected ? _accent.withValues(alpha: 0.22) : _bgCard,
                child: Text(
                  initials,
                  style: TextStyle(
                    color: isSelected ? _accent : _textSecondary,
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 5),
            Text(
              firstName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: isSelected ? _accent : _textMuted,
                fontSize: 11,
                fontWeight:
                    isSelected ? FontWeight.w700 : FontWeight.w400,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── ② Date bar ────────────────────────────────────────────────────────────

  Widget _buildDateBar() {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 14),
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      decoration: BoxDecoration(
        color: _bgCard,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Row(
        children: [
          IconButton(
            icon: const Icon(Icons.chevron_left_rounded,
                color: _textPrimary, size: 22),
            onPressed: () => _changeDate(-1),
            padding: EdgeInsets.zero,
          ),
          Expanded(
            child: AppBounce(
              scaleFactor: 0.95,
              onTap: () async {
                final date = await showDatePicker(
                  context: context,
                  initialDate: _selectedDate,
                  firstDate: DateTime(2024),
                  lastDate: DateTime.now(),
                  builder: (ctx, child) => Theme(
                    data: ThemeData.dark().copyWith(
                      colorScheme: const ColorScheme.dark(
                          primary: _accent, surface: _bgCard),
                    ),
                    child: child!,
                  ),
                );
                if (date != null) {
                  setState(() => _selectedDate = date);
                  _fetchData();
                }
              },
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    _isTodaySelected
                        ? 'Today'
                        : DateFormat('EEE, d MMM').format(_selectedDate),
                    style: const TextStyle(
                      color: _textPrimary,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (!_isTodaySelected) ...[
                    const SizedBox(width: 4),
                    Text(
                      DateFormat('yyyy').format(_selectedDate),
                      style: const TextStyle(color: _textMuted, fontSize: 13),
                    ),
                  ],
                  const SizedBox(width: 6),
                  const Icon(Icons.expand_more_rounded,
                      color: _accent, size: 18),
                ],
              ),
            ),
          ),
          IconButton(
            icon: Icon(
              Icons.chevron_right_rounded,
              color: _isTodaySelected ? _textMuted : _textPrimary,
              size: 22,
            ),
            onPressed: _isTodaySelected ? null : () => _changeDate(1),
            padding: EdgeInsets.zero,
          ),
        ],
      ),
    );
  }

  // ── ③ PRIMARY: Route map hero ─────────────────────────────────────────────
  // Taller than before (340px), "View Route Detail" CTA overlaid at bottom.

  Widget _buildRouteMapHero() {
    final allPoints = _pings.map((p) => p.latLng).toList();

    // Build one Polyline per segment (correct sequential path, distinct colours)
    final polylines = <Polyline>{};
    for (int i = 0; i < _segments.length; i++) {
      final seg = _segments[i];
      if (seg.path.length > 1) {
        polylines.add(Polyline(
          polylineId: PolylineId('seg_$i'),
          points: seg.path,
          color: seg.color,
          width: 5,
          startCap: Cap.roundCap,
          endCap: Cap.roundCap,
          jointType: JointType.round,
        ));
      }
    }

    // Start/end markers
    final markers = <Marker>{};
    if (allPoints.isNotEmpty) {
      markers.add(Marker(
        markerId: const MarkerId('route_start'),
        position: allPoints.first,
        icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueGreen),
        infoWindow: InfoWindow(
          title: 'Started',
          snippet: DateFormat('h:mm a').format(_pings.first.recordedAt),
        ),
      ));
      if (allPoints.length > 1) {
        markers.add(Marker(
          markerId: const MarkerId('route_end'),
          position: allPoints.last,
          icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueRed),
          infoWindow: InfoWindow(
            title: 'Last seen',
            snippet: DateFormat('h:mm a').format(_pings.last.recordedAt),
          ),
        ));
      }
    }

    final initialPos = allPoints.isNotEmpty
        ? CameraPosition(target: allPoints.first, zoom: 13)
        : const CameraPosition(target: LatLng(20.5937, 78.9629), zoom: 5);

    return Container(
      margin: const EdgeInsets.fromLTRB(0, 0, 0, 0),
      height: 340, // taller — the hero section
      child: Stack(
        children: [
          // ── Full-bleed map (no margin so it feels hero-scale) ─────────
          GoogleMap(
            initialCameraPosition: initialPos,
            onMapCreated: (c) {
              _mapController = c;
              _fitMapToPings(_pings);
            },
            gestureRecognizers: <Factory<OneSequenceGestureRecognizer>>{
              Factory<OneSequenceGestureRecognizer>(
                () => EagerGestureRecognizer(),
              ),
            },
            polylines: polylines,
            markers: markers,
            myLocationButtonEnabled: false,
            zoomControlsEnabled: false,
          ),

          // ── Loading overlay ───────────────────────────────────────────
          if (_isLoading)
            Positioned.fill(
              child: Container(
                color: Colors.black.withValues(alpha: 0.5),
                child: const Center(
                  child: CircularProgressIndicator(color: _accent, strokeWidth: 2),
                ),
              ),
            ),

          // ── Ping count badge (top-left) ──────────────────────────────
          if (_pings.isNotEmpty)
            Positioned(
              top: 12,
              left: 12,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.7),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.circle, color: _accent, size: 8),
                    const SizedBox(width: 5),
                    Text(
                      '${_pings.length} location points',
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11,
                          fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              ),
            ),

          // ── Segment legend (top-right, when multiple segments) ────────
          if (_segments.length > 1)
            Positioned(
              top: 12,
              right: 12,
              child: Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.72),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (int i = 0; i < _segments.length && i < 4; i++) ...[
                      if (i > 0) const SizedBox(height: 4),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 16,
                            height: 3,
                            decoration: BoxDecoration(
                              color: _segments[i].color,
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            _segments[i].journeyIndex >= 0
                                ? _journeys[_segments[i].journeyIndex].destinationName
                                : 'Walking',
                            style: const TextStyle(
                                color: Colors.white,
                                fontSize: 10,
                                fontWeight: FontWeight.w500),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),

          // ── "View route detail" CTA — bottom bar overlay ─────────────
          if (_pings.isNotEmpty)
            Positioned(
              bottom: 0,
              left: 0,
              right: 0,
              child: AppBounce(
                scaleFactor: 0.96,
                onTap: _showRouteDetail,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 20, vertical: 12),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        Colors.black.withValues(alpha: 0.0),
                        Colors.black.withValues(alpha: 0.85),
                      ],
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                    ),
                  ),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: _accent.withValues(alpha: 0.9),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(Icons.timeline_rounded,
                            color: Colors.white, size: 16),
                      ),
                      const SizedBox(width: 10),
                      const Text(
                        'View full route detail',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const Spacer(),
                      const Icon(Icons.chevron_right_rounded,
                          color: Colors.white70, size: 20),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  // ── Route breakdown strip ─────────────────────────────────────────────────

  Widget _buildRouteBreakdown() {
    final timeFmt = DateFormat('h:mm a');
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 6),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: _bgCard,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withValues(alpha: 0.07)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'ROUTE SEGMENTS',
            style: TextStyle(
              color: _textMuted,
              fontSize: 10,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.2,
            ),
          ),
          const SizedBox(height: 10),
          for (int i = 0; i < _segments.length; i++) ...[
            if (i > 0)
              Container(
                  height: 1,
                  margin: const EdgeInsets.symmetric(vertical: 8),
                  color: Colors.white.withValues(alpha: 0.06)),
            _buildSegmentRow(_segments[i], i, timeFmt),
          ],
        ],
      ),
    );
  }

  Widget _buildSegmentRow(_RouteSegment seg, int i, DateFormat fmt) {
    final repo = ref.read(journeyHistoryRepositoryProvider);
    final dist = seg.pings.length > 1
        ? repo.computeDayStats(seg.pings, 0).totalDistanceMeters
        : 0.0;
    final label = seg.journeyIndex >= 0
        ? _journeys[seg.journeyIndex].destinationName
        : 'Walk / commute';
    final start = seg.pings.first.recordedAt;
    final end = seg.pings.last.recordedAt;

    return AppBounce(
      scaleFactor: 0.96,
      onTap: () {
        final bounds = _boundsFrom(seg.path);
        if (bounds != null) {
          _mapController?.animateCamera(
              CameraUpdate.newLatLngBounds(bounds, 60));
        }
      },
      child: Row(
        children: [
          // Colour dot
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(
              color: seg.color,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label,
                    style: const TextStyle(
                        color: _textPrimary,
                        fontSize: 13,
                        fontWeight: FontWeight.w600)),
                const SizedBox(height: 2),
                Text(
                  '${fmt.format(start)} → ${fmt.format(end)}',
                  style: const TextStyle(color: _textMuted, fontSize: 11),
                ),
              ],
            ),
          ),
          Text(
            _formatDist(dist),
            style: const TextStyle(
                color: _textSecondary,
                fontSize: 12,
                fontWeight: FontWeight.w600),
          ),
          const SizedBox(width: 4),
          const Icon(Icons.map_rounded, color: _textMuted, size: 14),
        ],
      ),
    );
  }

  // ── ⑤ SECONDARY: compact stats card ──────────────────────────────────────

  Widget _buildStatsCard() {
    final s = _stats!;
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 6, 16, 6),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
      decoration: BoxDecoration(
        color: _bgCard,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withValues(alpha: 0.07)),
      ),
      child: Row(
        children: [
          _compactStat(Icons.route_rounded, _formatDist(s.totalDistanceMeters),
              'Distance', _accent),
          _vDivider(),
          _compactStat(Icons.flag_rounded,
              s.journeyCount == 0 ? '0' : '${s.journeyCount}',
              s.journeyCount == 1 ? 'Trip' : 'Trips', _accentGreen),
          _vDivider(),
          _compactStat(Icons.directions_walk_rounded,
              _formatDuration(s.timeOnMove), 'Moving', _accentAmber),
          _vDivider(),
          _compactStat(Icons.home_rounded,
              _formatDuration(s.timeStationary), 'At rest', _textSecondary),
        ],
      ),
    );
  }

  Widget _compactStat(IconData icon, String val, String label, Color color) {
    return Expanded(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: color, size: 15),
          const SizedBox(height: 4),
          Text(val,
              style: TextStyle(
                  color: color, fontSize: 13, fontWeight: FontWeight.w700)),
          const SizedBox(height: 1),
          Text(label,
              style:
                  const TextStyle(color: _textMuted, fontSize: 10),
              textAlign: TextAlign.center),
        ],
      ),
    );
  }

  Widget _vDivider() => Container(
      width: 1,
      height: 36,
      color: Colors.white.withValues(alpha: 0.07));

  // ── Section header ────────────────────────────────────────────────────────

  Widget _sectionHeader(String title, IconData icon, Color iconColor) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 6),
      child: Row(
        children: [
          Icon(icon, color: iconColor, size: 14),
          const SizedBox(width: 7),
          Text(
            title.toUpperCase(),
            style: const TextStyle(
              color: _textMuted,
              fontSize: 10,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.2,
            ),
          ),
        ],
      ),
    );
  }

  // ── Journey card ──────────────────────────────────────────────────────────

  Widget _buildJourneyCard(DayJourneySummary j, int index) {
    Color statusColor;
    IconData statusIcon;
    if (j.wasOnTime) {
      statusColor = _accentGreen;
      statusIcon = Icons.check_circle_rounded;
    } else if (j.status == 'active') {
      statusColor = _accent;
      statusIcon = Icons.directions_walk_rounded;
    } else if (j.status == 'completed') {
      statusColor = _accentAmber;
      statusIcon = Icons.access_time_rounded;
    } else {
      statusColor = _accentRed;
      statusIcon = Icons.warning_amber_rounded;
    }

    final timeFmt = DateFormat('h:mm a');
    final startStr = timeFmt.format(j.startedAt);
    final endStr = j.completedAt != null
        ? timeFmt.format(j.completedAt!)
        : j.status == 'active'
            ? 'Still going'
            : '—';
    final lineColor = _journeyColours[index % _journeyColours.length];

    final distanceKm = j.distanceMeters / 1000.0;
    final duration = (j.completedAt ?? DateTime.now()).difference(j.startedAt);
    final assessment = SafeTransitAiService().assessCompletedJourney(
      plannedDistanceKm: distanceKm > 0 ? (j.wasOnTime ? distanceKm : distanceKm * 0.8) : 2.0,
      actualDistanceKm: distanceKm > 0 ? distanceKm : 2.0,
      duration: duration,
      stationaryDuration: Duration(minutes: j.wasOnTime ? 3 : 15),
      startedAt: j.startedAt,
    );

    return AppBounce(
      scaleFactor: 0.97,
      onTap: () {
        if (j.pingPath.isNotEmpty) {
          final bounds = _boundsFrom(j.pingPath);
          if (bounds != null) {
            _mapController
                ?.animateCamera(CameraUpdate.newLatLngBounds(bounds, 60));
          }
        }
      },
      child: Container(
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 10),
        decoration: BoxDecoration(
          color: _bgCard,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
              color: statusColor.withValues(alpha: 0.25), width: 1.5),
          boxShadow: [
            BoxShadow(
                color: Colors.black.withValues(alpha: 0.15),
                blurRadius: 8,
                offset: const Offset(0, 3))
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(height: 3, color: lineColor),
              Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: statusColor.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(statusIcon, color: statusColor, size: 22),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(j.destinationName,
                              style: const TextStyle(
                                  color: _textPrimary,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 14),
                              overflow: TextOverflow.ellipsis),
                          const SizedBox(height: 3),
                          Text('$startStr → $endStr',
                              style: const TextStyle(
                                  color: _textMuted, fontSize: 12)),
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              _pill(j.arrivalStatusLabel, statusColor),
                              const SizedBox(width: 6),
                              _aiSafetyPill(context, j, assessment),
                              if (j.distanceMeters > 0) ...[
                                const SizedBox(width: 6),
                                _pill(_formatDist(j.distanceMeters), _textMuted),
                              ],
                            ],
                          ),
                        ],
                      ),
                    ),
                    if (j.pingPath.isNotEmpty)
                      const Icon(Icons.map_rounded,
                          color: _textMuted, size: 15),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _pill(String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color == _textMuted ? _textSecondary : color,
          fontSize: 11,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  Widget _aiSafetyPill(BuildContext context, DayJourneySummary j, SafeTransitAssessment assessment) {
    Color color;
    IconData icon;
    String text;
    switch (assessment.level) {
      case JourneySafetyLevel.safe:
        color = _accentGreen;
        icon = Icons.verified_user_rounded;
        text = 'AI Safe';
        break;
      case JourneySafetyLevel.caution:
        color = _accentAmber;
        icon = Icons.warning_amber_rounded;
        text = 'AI Caution';
        break;
      case JourneySafetyLevel.threatAlert:
        color = _accentRed;
        icon = Icons.gpp_bad_rounded;
        text = 'AI Anomaly';
        break;
    }

    return AppBounce(
      scaleFactor: 0.92,
      onTap: () => _showAiDetailsDialog(context, j, assessment),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: color.withValues(alpha: 0.4), width: 1),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: color, size: 11),
            const SizedBox(width: 3),
            Text(
              text,
              style: TextStyle(
                color: color,
                fontSize: 10,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showAiDetailsDialog(BuildContext context, DayJourneySummary j, SafeTransitAssessment assessment) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: _bgCard,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20), side: const BorderSide(color: Colors.white12)),
        title: const Row(
          children: [
            Icon(Icons.psychology_rounded, color: _accent, size: 24),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                'Safe Transit AI Report',
                style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              j.destinationName,
              style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.black26,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                assessment.statusDescription,
                style: TextStyle(
                  color: assessment.isSafe ? _accentGreen : (assessment.isCaution ? _accentAmber : _accentRed),
                  fontSize: 12,
                ),
              ),
            ),
            const SizedBox(height: 12),
            _diagRow('Transit Context', '${assessment.areaType} (${assessment.isNight ? "Night" : "Day"})'),
            _diagRow('Telemetry Detour', '${(assessment.deviationRatio * 100).toStringAsFixed(1)}% off-path'),
            _diagRow('Stationary Stop', '${assessment.idleMinutes} minutes'),
            _diagRow('ML Classification', assessment.statusTitle),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close', style: TextStyle(color: _accent)),
          ),
        ],
      ),
    );
  }

  Widget _diagRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: const TextStyle(color: Colors.white54, fontSize: 12)),
          Text(value, style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }

  // ── Empty / Error ─────────────────────────────────────────────────────────

  Widget _buildEmptyState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(40),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                color: _bgCard,
                shape: BoxShape.circle,
                border: Border.all(
                    color: Colors.white.withValues(alpha: 0.08), width: 1.5),
              ),
              child: const Icon(Icons.route_rounded,
                  color: _textMuted, size: 32),
            ),
            const SizedBox(height: 18),
            const Text('No trips recorded',
                style: TextStyle(
                    color: _textPrimary,
                    fontSize: 18,
                    fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            const Text(
              'Location is recorded while the app\nis open or during an active journey.',
              style: TextStyle(color: _textMuted, fontSize: 13, height: 1.5),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildErrorState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(40),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 60,
              height: 60,
              decoration: BoxDecoration(
                color: _accentRed.withValues(alpha: 0.1),
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.cloud_off_rounded,
                  color: _accentRed, size: 28),
            ),
            const SizedBox(height: 14),
            const Text("Couldn't load history",
                style: TextStyle(
                    color: _textPrimary,
                    fontSize: 16,
                    fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            Text(_errorMessage ?? 'An unknown error occurred.',
                style: const TextStyle(color: _textMuted, fontSize: 12),
                textAlign: TextAlign.center),
            const SizedBox(height: 18),
            ElevatedButton.icon(
              icon: const Icon(Icons.refresh_rounded, color: Colors.white),
              label: const Text('Try again',
                  style: TextStyle(
                      color: Colors.white, fontWeight: FontWeight.w700)),
              style: ElevatedButton.styleFrom(
                backgroundColor: _accent,
                padding: const EdgeInsets.symmetric(
                    horizontal: 24, vertical: 12),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
                elevation: 0,
              ),
              onPressed: _fetchData,
            ),
          ],
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Route detail bottom sheet — scrub through the day's movement chronologically
// ─────────────────────────────────────────────────────────────────────────────

class _RouteDetailSheet extends StatefulWidget {
  final List<LocationPing> pings;
  final List<_RouteSegment> segments;
  final List<DayJourneySummary> journeys;
  final String Function(double) formatDist;
  final void Function(LocationPing) onPingSelected;

  const _RouteDetailSheet({
    required this.pings,
    required this.segments,
    required this.journeys,
    required this.formatDist,
    required this.onPingSelected,
  });

  @override
  State<_RouteDetailSheet> createState() => _RouteDetailSheetState();
}

class _RouteDetailSheetState extends State<_RouteDetailSheet> {
  late int _idx;

  @override
  void initState() {
    super.initState();
    _idx = 0;
  }

  LocationPing get _current => widget.pings[_idx];

  // Distance from ping 0 to current index
  double _distToNow() {
    double total = 0.0;
    for (int i = 1; i <= _idx && i < widget.pings.length; i++) {
      total += _haversine(widget.pings[i - 1], widget.pings[i]);
    }
    return total;
  }

  double _haversine(LocationPing a, LocationPing b) {
    const r = 6371000.0;
    final lat1 = a.latitude * math.pi / 180;
    final lat2 = b.latitude * math.pi / 180;
    final dLat = (b.latitude - a.latitude) * math.pi / 180;
    final dLon = (b.longitude - a.longitude) * math.pi / 180;
    final x = math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(lat1) *
            math.cos(lat2) *
            math.sin(dLon / 2) *
            math.sin(dLon / 2);
    return r * 2 * math.atan2(math.sqrt(x), math.sqrt(1 - x));
  }

  // Find which segment this ping index belongs to
  Color _colorForIndex(int idx) {
    final ping = widget.pings[idx];
    for (final seg in widget.segments) {
      if (seg.pings.contains(ping)) return seg.color;
    }
    return _accent;
  }

  @override
  Widget build(BuildContext context) {
    final timeFmt = DateFormat('h:mm a');
    final dateFmt = DateFormat('EEE d MMM');
    final total = widget.pings.length;
    final color = _colorForIndex(_idx);
    final dist = _distToNow();

    return DraggableScrollableSheet(
      initialChildSize: 0.65,
      minChildSize: 0.4,
      maxChildSize: 0.92,
      expand: false,
      builder: (ctx, scrollCtrl) => Container(
        decoration: const BoxDecoration(
          color: _bgDeep,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          children: [
            // ── Handle ──────────────────────────────────────────────────
            const SizedBox(height: 12),
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.white24,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 14),

            // ── Header ───────────────────────────────────────────────────
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Row(
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'ROUTE DETAIL',
                        style: TextStyle(
                          color: _textMuted,
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1.2,
                        ),
                      ),
                      Text(
                        dateFmt.format(_current.recordedAt),
                        style: const TextStyle(
                          color: _textPrimary,
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                  const Spacer(),
                  // Current time badge
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                          color: color.withValues(alpha: 0.3)),
                    ),
                    child: Text(
                      timeFmt.format(_current.recordedAt),
                      style: TextStyle(
                        color: color,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // ── Current ping stats ────────────────────────────────────────
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Row(
                children: [
                  _infoChip(Icons.route_rounded,
                      widget.formatDist(dist), 'Traveled', color),
                  const SizedBox(width: 10),
                  _infoChip(Icons.battery_std_rounded,
                      '${_current.batteryLevel}%', 'Battery', _accentGreen),
                  const SizedBox(width: 10),
                  _infoChip(Icons.pin_drop_rounded,
                      '${_idx + 1} / $total', 'Point', _textMuted),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // ── Scrubber ──────────────────────────────────────────────────
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  IconButton(
                    icon: const Icon(Icons.skip_previous_rounded,
                        color: _textPrimary, size: 28),
                    onPressed: _idx > 0
                        ? () => setState(() => _idx = 0)
                        : null,
                    padding: EdgeInsets.zero,
                  ),
                  IconButton(
                    icon: const Icon(Icons.chevron_left_rounded,
                        color: _textPrimary, size: 28),
                    onPressed: _idx > 0
                        ? () => setState(() => _idx--)
                        : null,
                    padding: EdgeInsets.zero,
                  ),
                  Expanded(
                    child: SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        activeTrackColor: color,
                        inactiveTrackColor: Colors.white12,
                        thumbColor: color,
                        overlayColor: color.withValues(alpha: 0.2),
                        trackHeight: 3,
                        thumbShape:
                            const RoundSliderThumbShape(enabledThumbRadius: 8),
                      ),
                      child: Slider(
                        min: 0,
                        max: (total - 1).toDouble(),
                        value: _idx.toDouble(),
                        onChanged: (v) =>
                            setState(() => _idx = v.round()),
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.chevron_right_rounded,
                        color: _textPrimary, size: 28),
                    onPressed: _idx < total - 1
                        ? () => setState(() => _idx++)
                        : null,
                    padding: EdgeInsets.zero,
                  ),
                  IconButton(
                    icon: const Icon(Icons.skip_next_rounded,
                        color: _textPrimary, size: 28),
                    onPressed: _idx < total - 1
                        ? () => setState(() => _idx = total - 1)
                        : null,
                    padding: EdgeInsets.zero,
                  ),
                ],
              ),
            ),

            // ── Divider ───────────────────────────────────────────────────
            Container(
                height: 1,
                margin: const EdgeInsets.symmetric(
                    horizontal: 20, vertical: 8),
                color: Colors.white.withValues(alpha: 0.07)),

            // ── "Fly to this point" CTA ───────────────────────────────────
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  icon: const Icon(Icons.my_location_rounded,
                      color: Colors.white, size: 18),
                  label: const Text(
                    'Go to this point on map',
                    style: TextStyle(
                        color: Colors.white, fontWeight: FontWeight.w700),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _accent,
                    padding:
                        const EdgeInsets.symmetric(vertical: 13),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12)),
                    elevation: 0,
                  ),
                  onPressed: () => widget.onPingSelected(_current),
                ),
              ),
            ),
            const SizedBox(height: 16),

            // ── Chronological event list ──────────────────────────────────
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 6),
              child: Row(
                children: [
                  const Icon(Icons.list_alt_rounded,
                      color: _textMuted, size: 14),
                  const SizedBox(width: 6),
                  const Text(
                    'TIMELINE',
                    style: TextStyle(
                      color: _textMuted,
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1.2,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView.builder(
                controller: scrollCtrl,
                padding:
                    const EdgeInsets.fromLTRB(20, 0, 20, 20),
                itemCount: widget.pings.length,
                itemBuilder: (ctx, i) {
                  final ping = widget.pings[i];
                  final isCurrent = i == _idx;
                  final segColor = _colorForIndex(i);
                  return GestureDetector(
                    onTap: () => setState(() => _idx = i),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 150),
                      margin: const EdgeInsets.only(bottom: 2),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: isCurrent
                            ? segColor.withValues(alpha: 0.15)
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: isCurrent
                              ? segColor.withValues(alpha: 0.4)
                              : Colors.transparent,
                        ),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 8,
                            height: 8,
                            decoration: BoxDecoration(
                              color: isCurrent ? segColor : Colors.white24,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Text(
                            timeFmt.format(ping.recordedAt),
                            style: TextStyle(
                              color: isCurrent
                                  ? _textPrimary
                                  : _textMuted,
                              fontSize: 12,
                              fontWeight: isCurrent
                                  ? FontWeight.w700
                                  : FontWeight.w400,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Text(
                            '🔋 ${ping.batteryLevel}%',
                            style: const TextStyle(
                                color: _textMuted, fontSize: 11),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _infoChip(
      IconData icon, String val, String label, Color color) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(12),
          border:
              Border.all(color: color.withValues(alpha: 0.2)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: color, size: 15),
            const SizedBox(height: 3),
            Text(val,
                style: TextStyle(
                    color: color,
                    fontSize: 13,
                    fontWeight: FontWeight.w700),
                maxLines: 1,
                overflow: TextOverflow.ellipsis),
            Text(label,
                style: const TextStyle(
                    color: _textMuted, fontSize: 10)),
          ],
        ),
      ),
    );
  }
}
