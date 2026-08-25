import 'dart:math';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../shared/models/user_profile.dart';
import 'models/circle_model.dart';

class FamilyCircleRepository {
  final SupabaseClient _supabase;

  FamilyCircleRepository(this._supabase);

  String _generateInviteCode() {
    const chars = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
    final rnd = Random();
    return String.fromCharCodes(Iterable.generate(
      6,
      (_) => chars.codeUnitAt(rnd.nextInt(chars.length)),
    ));
  }

  Future<CircleModel> createCircle(String name) async {
    final userId = _supabase.auth.currentUser?.id;
    if (userId == null) throw Exception('User not authenticated');

    final inviteCode = _generateInviteCode();

    final response = await _supabase.from('circles').insert({
      'name': name,
      'owner_id': userId,
      'invite_code': inviteCode,
    }).select().single();

    final circle = CircleModel.fromJson(response);

    await _supabase.from('circle_members').insert({
      'circle_id': circle.id,
      'user_id': userId,
      'role': 'owner',
    });

    return circle;
  }

  Future<CircleModel> joinCircle(String inviteCode) async {
    final userId = _supabase.auth.currentUser?.id;
    if (userId == null) throw Exception('User not authenticated');

    final rpcResponse = await _supabase.rpc(
      'get_circle_by_invite_code',
      params: {'code': inviteCode.toUpperCase()},
    );

    if (rpcResponse == null || (rpcResponse as List).isEmpty) {
      throw Exception('Invalid invite code');
    }

    final circleId = rpcResponse[0]['id'] as String;

    // Check if already a member
    final existingMember = await _supabase
        .from('circle_members')
        .select()
        .eq('circle_id', circleId)
        .eq('user_id', userId)
        .maybeSingle();

    if (existingMember == null) {
      await _supabase.from('circle_members').insert({
        'circle_id': circleId,
        'user_id': userId,
        'role': 'member',
      });
    }

    // Now that the user is a member, RLS allows reading the full circle details
    final fullCircleResponse = await _supabase
        .from('circles')
        .select()
        .eq('id', circleId)
        .single();

    return CircleModel.fromJson(fullCircleResponse);
  }

  Future<CircleModel?> fetchMyCircle() async {
    final userId = _supabase.auth.currentUser?.id;
    if (userId == null) return null;

    final memberResponse = await _supabase
        .from('circle_members')
        .select('circle_id')
        .eq('user_id', userId)
        .maybeSingle();

    if (memberResponse == null) return null;

    final circleId = memberResponse['circle_id'] as String;

    final circleResponse = await _supabase
        .from('circles')
        .select()
        .eq('id', circleId)
        .single();

    return CircleModel.fromJson(circleResponse);
  }

  Stream<List<UserProfile>> streamCircleMembers(String circleId) {
    return _supabase
        .from('circle_members')
        .stream(primaryKey: ['circle_id', 'user_id'])
        .eq('circle_id', circleId)
        .asyncMap((membersData) async {
          if (membersData.isEmpty) return [];

          final userIds = membersData.map((m) => m['user_id'] as String).toList();
          final roles = {for (var m in membersData) m['user_id'] as String: m['role'] as String};

          final profilesResponse = await _supabase
              .from('profiles')
              .select()
              .inFilter('id', userIds);

          return (profilesResponse as List<dynamic>).map((p) {
            final profile = UserProfile.fromJson(p);
            return UserProfile(
              id: profile.id,
              fullName: profile.fullName,
              email: profile.email,
              phoneNumber: profile.phoneNumber,
              isSafe: profile.isSafe,
              role: roles[profile.id],
            );
          }).toList();
        });
  }
}
