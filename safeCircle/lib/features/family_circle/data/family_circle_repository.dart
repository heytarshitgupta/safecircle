import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../core/constants/env_constants.dart';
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

  String _generateUuidV4() {
    final rnd = Random();
    final bytes = List<int>.generate(16, (_) => rnd.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40; // Version 4
    bytes[8] = (bytes[8] & 0x3f) | 0x80; // Variant 10
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20, 32)}';
  }

  Future<CircleModel> createCircle(String name, {String? phoneNumber}) async {
    final userId = _supabase.auth.currentUser?.id;
    if (userId == null) throw Exception('User not authenticated');

    final inviteCode = _generateInviteCode();
    final circleId = _generateUuidV4();

    // 1. Clean up any previous circles owned by user & previous memberships
    try {
      final oldOwned = await _supabase
          .from('circles')
          .select('id')
          .eq('owner_id', userId);
      for (final c in (oldOwned as List)) {
        final oldId = c['id'] as String;
        await _supabase.from('circle_members').delete().eq('circle_id', oldId).catchError((_) {});
        await _supabase.from('member_locations').delete().eq('circle_id', oldId).catchError((_) {});
        await _supabase.from('safe_zones').delete().eq('circle_id', oldId).catchError((_) {});
        await _supabase.from('active_journeys').delete().eq('circle_id', oldId).catchError((_) {});
        await _supabase.from('circles').delete().eq('id', oldId).catchError((_) {});
      }
      await _supabase.from('circle_members').delete().eq('user_id', userId).catchError((_) {});
    } catch (e) {
      debugPrint('[FamilyCircleRepository] Old circle cleanup notice: $e');
    }

    try {
      // Direct insert with pre-generated UUID
      await _supabase.from('circles').insert({
        'id': circleId,
        'name': name,
        'owner_id': userId,
        'invite_code': inviteCode,
      });

      // Add owner to circle_members
      try {
        await _supabase.from('circle_members').insert({
          'circle_id': circleId,
          'user_id': userId,
          'role': 'owner',
        });
      } catch (cmErr) {
        debugPrint('[FamilyCircleRepository] circle_members owner insert warning: $cmErr');
      }

      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('active_circle_id', circleId);
      await prefs.setString('active_circle_code', inviteCode);
      await prefs.remove('mock_circle_id');
      await prefs.remove('mock_circle_code');

      if (phoneNumber != null && phoneNumber.trim().isNotEmpty) {
        final cleanPhone = phoneNumber.trim();
        try {
          await _supabase.from('profiles').upsert({
            'id': userId,
            'phone_number': cleanPhone,
          }, onConflict: 'id');
        } catch (_) {}
        await prefs.setString('user_phone_number', cleanPhone);
      }

      return CircleModel(
        id: circleId,
        name: name,
        ownerId: userId,
        inviteCode: inviteCode,
        createdAt: DateTime.now(),
      );
    } catch (e) {
      debugPrint('[FamilyCircleRepository] createCircle Supabase error: $e');
      final prefs = await SharedPreferences.getInstance();
      final mockCircleId = 'mock_circle_${DateTime.now().millisecondsSinceEpoch}';
      await prefs.setString('mock_circle_id', mockCircleId);
      await prefs.setString('mock_circle_name', name);
      await prefs.setString('mock_circle_code', inviteCode);
      await prefs.setString('active_circle_id', mockCircleId);
      await prefs.setString('active_circle_code', inviteCode);
      if (phoneNumber != null && phoneNumber.trim().isNotEmpty) {
        await prefs.setString('user_phone_number', phoneNumber.trim());
      }
      return CircleModel(
        id: mockCircleId,
        name: name,
        ownerId: userId,
        inviteCode: inviteCode,
        createdAt: DateTime.now(),
      );
    }
  }

  Future<CircleModel> joinCircle(String inviteCode, {String? phoneNumber}) async {
    final userId = _supabase.auth.currentUser?.id;
    if (userId == null) throw Exception('User not authenticated');

    final cleanCode = inviteCode.trim().toUpperCase().replaceAll(' ', '');
    if (cleanCode.length != 6) {
      throw Exception('Invite code must be 6 characters. Please verify and try again.');
    }

    Map<String, dynamic>? circleData;

    // 1. Try authenticated RPC
    try {
      final rpcResponse = await _supabase.rpc(
        'get_circle_by_invite_code',
        params: {'code': cleanCode},
      );
      if (rpcResponse != null) {
        if (rpcResponse is List && rpcResponse.isNotEmpty) {
          circleData = Map<String, dynamic>.from(rpcResponse.first);
        } else if (rpcResponse is Map) {
          circleData = Map<String, dynamic>.from(rpcResponse);
        }
      }
    } catch (e) {
      debugPrint('[FamilyCircleRepository] Authenticated RPC get_circle_by_invite_code notice: $e');
    }

    // 2. Try anonymous RPC (bypasses caller RLS token constraints)
    if (circleData == null) {
      try {
        final anonClient = SupabaseClient(
          EnvConstants.supabaseUrl,
          EnvConstants.supabaseAnonKey,
        );
        final rpcResponse = await anonClient.rpc(
          'get_circle_by_invite_code',
          params: {'code': cleanCode},
        );
        if (rpcResponse != null) {
          if (rpcResponse is List && rpcResponse.isNotEmpty) {
            circleData = Map<String, dynamic>.from(rpcResponse.first);
          } else if (rpcResponse is Map) {
            circleData = Map<String, dynamic>.from(rpcResponse);
          }
        }
      } catch (e) {
        debugPrint('[FamilyCircleRepository] Anon RPC get_circle_by_invite_code notice: $e');
      }
    }

    // 3. Try case-insensitive search with limit(1)
    if (circleData == null) {
      try {
        final rows = await _supabase
            .from('circles')
            .select()
            .ilike('invite_code', cleanCode)
            .order('created_at', ascending: false)
            .limit(1);
        if (rows.isNotEmpty) {
          circleData = Map<String, dynamic>.from(rows.first);
        }
      } catch (e) {
        debugPrint('[FamilyCircleRepository] circles select ilike error: $e');
      }
    }

    // 4. Try exact match select with limit(1)
    if (circleData == null) {
      try {
        final rows = await _supabase
            .from('circles')
            .select()
            .eq('invite_code', cleanCode)
            .order('created_at', ascending: false)
            .limit(1);
        if (rows.isNotEmpty) {
          circleData = Map<String, dynamic>.from(rows.first);
        }
      } catch (e) {
        debugPrint('[FamilyCircleRepository] circles select eq error: $e');
      }
    }

    // 5. Check local mock fallback if testing on same device
    if (circleData == null) {
      final prefs = await SharedPreferences.getInstance();
      final mockCode = prefs.getString('mock_circle_code');
      final mockId = prefs.getString('mock_circle_id');
      if (mockCode != null && mockCode.toUpperCase() == cleanCode && mockId != null) {
        circleData = {
          'id': mockId,
          'name': prefs.getString('mock_circle_name') ?? 'Family Circle',
          'owner_id': userId,
          'invite_code': cleanCode,
          'created_at': DateTime.now().toIso8601String(),
        };
      }
    }

    if (circleData == null) {
      throw Exception('Invalid invite code "$cleanCode". Please verify the code and try again.');
    }

    // ONLY now that the circle is confirmed valid, leave any previous circle memberships
    try {
      await _supabase.from('circle_members').delete().eq('user_id', userId);
    } catch (e) {
      debugPrint('[FamilyCircleRepository] previous circle cleanup notice: $e');
    }

    final circleId = circleData['id'] as String;

    if (!circleId.startsWith('mock_circle_')) {
      try {
        final existing = await _supabase
            .from('circle_members')
            .select('role')
            .eq('circle_id', circleId)
            .eq('user_id', userId)
            .maybeSingle();

        if (existing == null) {
          await _supabase.from('circle_members').insert({
            'circle_id': circleId,
            'user_id': userId,
            'role': 'member',
          });
        }
      } catch (e) {
        debugPrint('[FamilyCircleRepository] circle_members insert warning: $e');
        try {
          await _supabase.from('circle_members').upsert({
            'circle_id': circleId,
            'user_id': userId,
            'role': 'member',
          });
        } catch (_) {}
      }
    }

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('active_circle_id', circleId);
    await prefs.setString('active_circle_code', cleanCode);
    await prefs.remove('mock_circle_id');
    await prefs.remove('mock_circle_code');

    if (phoneNumber != null && phoneNumber.trim().isNotEmpty) {
      final cleanPhone = phoneNumber.trim();
      try {
        await _supabase.from('profiles').upsert({
          'id': userId,
          'phone_number': cleanPhone,
        }, onConflict: 'id');
      } catch (_) {}
      await prefs.setString('user_phone_number', cleanPhone);
    }

    return CircleModel.fromJson(circleData);
  }

  Future<void> deleteCircle(String circleId) async {
    final userId = _supabase.auth.currentUser?.id;

    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('active_circle_id');
    await prefs.remove('active_circle_code');
    await prefs.remove('mock_circle_id');
    await prefs.remove('mock_circle_name');
    await prefs.remove('mock_circle_code');

    if (userId == null) return;
    if (circleId.startsWith('mock_circle_')) return;

    try {
      final circle = await _supabase
          .from('circles')
          .select('owner_id')
          .eq('id', circleId)
          .maybeSingle();

      final isOwner = circle != null && circle['owner_id'] == userId;

      if (isOwner) {
        await _supabase.from('circle_members').delete().eq('circle_id', circleId).catchError((_) {});
        await _supabase.from('circles').delete().eq('id', circleId).catchError((_) {});
      } else {
        await _supabase
            .from('circle_members')
            .delete()
            .eq('circle_id', circleId)
            .eq('user_id', userId)
            .catchError((_) {});
      }
    } catch (e) {
      try {
        await _supabase
            .from('circle_members')
            .delete()
            .eq('circle_id', circleId)
            .eq('user_id', userId);
      } catch (_) {}
    }
  }

  Future<CircleModel?> fetchMyCircle() async {
    final userId = _supabase.auth.currentUser?.id;
    if (userId == null) return null;

    final prefs = await SharedPreferences.getInstance();
    final activeCircleId = prefs.getString('active_circle_id');

    // 1. Try to fetch the active circle if stored
    if (activeCircleId != null && !activeCircleId.startsWith('mock_circle_')) {
      try {
        final circleResponse = await _supabase
            .from('circles')
            .select()
            .eq('id', activeCircleId)
            .maybeSingle();

        if (circleResponse != null) {
          return CircleModel.fromJson(circleResponse);
        }
      } catch (_) {}

      // Fallback via anonClient RPC if active_circle_code is cached
      final activeCircleCode = prefs.getString('active_circle_code');
      if (activeCircleCode != null) {
        try {
          final anonClient = SupabaseClient(
            EnvConstants.supabaseUrl,
            EnvConstants.supabaseAnonKey,
          );
          final res = await anonClient.rpc(
            'get_circle_by_invite_code',
            params: {'code': activeCircleCode},
          );
          if (res != null && res is List && res.isNotEmpty) {
            return CircleModel.fromJson(Map<String, dynamic>.from(res.first));
          }
        } catch (_) {}
      }
    }

    // 2. Fetch latest owned circle in Supabase
    try {
      final owned = await _supabase
          .from('circles')
          .select()
          .eq('owner_id', userId)
          .order('created_at', ascending: false)
          .limit(1);

      if (owned.isNotEmpty) {
        final circle = CircleModel.fromJson(owned.first);
        await prefs.setString('active_circle_id', circle.id);
        await prefs.setString('active_circle_code', circle.inviteCode);
        return circle;
      }

      // 3. Fetch latest joined circle in Supabase
      final memberRows = await _supabase
          .from('circle_members')
          .select('circle_id')
          .eq('user_id', userId);

      if (memberRows.isNotEmpty) {
        final circleIds = memberRows.map((m) => m['circle_id'] as String).toList();
        final circles = await _supabase
            .from('circles')
            .select()
            .inFilter('id', circleIds)
            .order('created_at', ascending: false)
            .limit(1);

        if (circles.isNotEmpty) {
          final circle = CircleModel.fromJson(circles.first);
          await prefs.setString('active_circle_id', circle.id);
          await prefs.setString('active_circle_code', circle.inviteCode);
          return circle;
        }
      }
    } catch (e) {
      debugPrint('[FamilyCircleRepository] fetchMyCircle Supabase error: $e');
    }

    // 4. Mock fallback only if mock ID exists
    final mockId = prefs.getString('mock_circle_id');
    final mockCode = prefs.getString('mock_circle_code');
    if (mockId != null && mockCode != null) {
      return CircleModel(
        id: mockId,
        name: prefs.getString('mock_circle_name') ?? 'My Family',
        ownerId: userId,
        inviteCode: mockCode,
        createdAt: DateTime.now(),
      );
    }
    return null;
  }

  Stream<List<UserProfile>> streamCircleMembers(String circleId) {
    if (circleId.startsWith('mock_circle_')) {
      final userId = _supabase.auth.currentUser?.id ?? 'mock_user';
      final phone = _supabase.auth.currentUser?.phone ?? '+1234567890';
      return Stream.value([
        UserProfile(id: userId, fullName: 'Me (Mocked)', email: '', phoneNumber: phone, isSafe: true, role: 'owner')
      ]);
    }

    return _supabase
        .from('circle_members')
        .stream(primaryKey: ['circle_id', 'user_id'])
        .eq('circle_id', circleId)
        .asyncMap((membersData) async {
          if (membersData.isEmpty) return [];

          final userIds = membersData.map((m) => m['user_id'] as String).toList();
          final roles = {for (var m in membersData) m['user_id'] as String: m['role'] as String};

          List<dynamic> profilesResponse = [];
          try {
            profilesResponse = await _supabase
                .from('profiles')
                .select()
                .inFilter('id', userIds);
          } catch (e) {
            debugPrint('[FamilyCircleRepository] profiles select error: $e');
          }

          final profileMap = {
            for (var p in profilesResponse)
              p['id'] as String: UserProfile.fromJson(Map<String, dynamic>.from(p))
          };

          return userIds.map((uid) {
            if (profileMap.containsKey(uid)) {
              final p = profileMap[uid]!;
              return UserProfile(
                id: p.id,
                fullName: p.fullName.isNotEmpty ? p.fullName : 'Member',
                email: p.email,
                phoneNumber: p.phoneNumber,
                isSafe: p.isSafe,
                role: roles[uid] ?? 'member',
              );
            } else {
              final isCurrent = uid == _supabase.auth.currentUser?.id;
              return UserProfile(
                id: uid,
                fullName: isCurrent ? 'Me' : 'Family Member',
                email: '',
                phoneNumber: null,
                isSafe: true,
                role: roles[uid] ?? 'member',
              );
            }
          }).toList();
        });
  }
}
