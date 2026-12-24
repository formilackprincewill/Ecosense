import 'dart:math';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:ecosense/models/data_point.dart';
import 'package:ecosense/models/user.dart';

class DataService {
  final SupabaseClient? _client;

  DataService({SupabaseClient? client}) : _client = client;

  SupabaseClient get _supabase => _client ?? Supabase.instance.client;

  /// Fetches the latest global environmental data points with contributor display names.
  Future<List<DataPoint>> fetchLatestGlobalData({int limit = 20}) async {
    try {
      final List<dynamic> data = await _supabase
          .from('data_points')
          .select('*, users(display_name)')
          .order('timestamp', ascending: false)
          .limit(limit);

      return data
          .map((json) => DataPoint.fromJson(Map<String, dynamic>.from(json as Map)))
          .toList();
    } catch (_) {
      // Fallback without join if FK alias differs
      try {
        final List<dynamic> data = await _supabase
            .from('data_points')
            .select()
            .order('timestamp', ascending: false)
            .limit(limit);
        return data
            .map((json) => DataPoint.fromJson(Map<String, dynamic>.from(json as Map)))
            .toList();
      } catch (_) {
        return [];
      }
    }
  }

  /// Fetches filtered data points by optional date range and optional radius around a center point.
  Future<List<DataPoint>> fetchFilteredDataPoints({
    DateTime? startDate,
    DateTime? endDate,
    double? centerLat,
    double? centerLng,
    double? radiusKm,
    int limit = 200,
  }) async {
    // Prefer server-side Haversine RPC when spatial radius filtering is active
    if (centerLat != null && centerLng != null && radiusKm != null) {
      try {
        final dynamic rpcResult = await _supabase.rpc(
          'get_data_points_in_radius',
          params: {
            'p_lat': centerLat,
            'p_lng': centerLng,
            'p_radius_km': radiusKm,
            'p_start': startDate?.toUtc().toIso8601String(),
            'p_end': endDate?.toUtc().toIso8601String(),
            'p_limit': limit,
          },
        );
        if (rpcResult is List) {
          return rpcResult
              .map((j) => DataPoint.fromJson(Map<String, dynamic>.from(j as Map)))
              .toList();
        }
      } catch (_) {
        // Fall through to standard PostgREST + client-side Haversine filtering
      }
    }

    try {
      dynamic query = _supabase
          .from('data_points')
          .select('*, users(display_name)');

      if (startDate != null) {
        query = query.gte('timestamp', startDate.toUtc().toIso8601String());
      }
      if (endDate != null) {
        query = query.lte('timestamp', endDate.toUtc().toIso8601String());
      }

      final List<dynamic> raw =
          await query.order('timestamp', ascending: false).limit(limit);

      var points = raw
          .map((json) => DataPoint.fromJson(Map<String, dynamic>.from(json as Map)))
          .toList();

      if (centerLat != null && centerLng != null && radiusKm != null) {
        points = points
            .where(
              (dp) =>
                  haversineDistanceKm(
                    centerLat,
                    centerLng,
                    dp.latitude,
                    dp.longitude,
                  ) <=
                  radiusKm,
            )
            .toList();
      }
      return points;
    } catch (_) {
      return [];
    }
  }

  /// Fetches the top users based on points.
  Future<List<UserProfile>> fetchLeaderboard({int limit = 50}) async {
    try {
      final List<dynamic> data = await _supabase
          .from('users')
          .select()
          .order('points', ascending: false)
          .limit(limit);

      return data
          .map((json) => UserProfile.fromJson(Map<String, dynamic>.from(json as Map)))
          .toList();
    } catch (_) {
      return [];
    }
  }

  /// Fetches top contributors over a recent window (e.g. last 7 days) by counting readings.
  Future<List<UserProfile>> fetchRecentLeaderboard({
    int days = 7,
    int limit = 50,
  }) async {
    try {
      final cutoff = DateTime.now().toUtc().subtract(Duration(days: days));
      final List<dynamic> rows = await _supabase
          .from('data_points')
          .select('author_id, submitted_by_name, users(id, display_name, email, avatar_url)')
          .gte('timestamp', cutoff.toIso8601String())
          .limit(1000);

      final Map<String, ({String name, String email, String? avatar, int count})>
          tally = {};

      for (final item in rows) {
        final map = Map<String, dynamic>.from(item as Map);
        final uid = (map['author_id'] ?? '').toString();
        if (uid.isEmpty) continue;
        final userMap = map['users'] is Map
            ? Map<String, dynamic>.from(map['users'] as Map)
            : null;
        final name = (userMap?['display_name'] ??
                map['submitted_by_name'] ??
                'Anonymous')
            .toString();
        final email = (userMap?['email'] ?? '').toString();
        final avatar = userMap?['avatar_url']?.toString();

        final prev = tally[uid];
        tally[uid] = (
          name: prev?.name ?? name,
          email: prev?.email ?? email,
          avatar: prev?.avatar ?? avatar,
          count: (prev?.count ?? 0) + 1,
        );
      }

      final profiles = tally.entries
          .map(
            (e) => UserProfile(
              userId: e.key,
              name: e.value.name,
              email: e.value.email,
              points: e.value.count * 10,
              photoUrl: e.value.avatar,
            ),
          )
          .toList()
        ..sort((a, b) => b.points.compareTo(a.points));

      return profiles.take(limit).toList();
    } catch (_) {
      return [];
    }
  }

  /// Fetches the single most recent global data point.
  Future<DataPoint?> fetchMostRecentGlobalDataPoint() async {
    final latest = await fetchLatestGlobalData(limit: 1);
    return latest.isNotEmpty ? latest.first : null;
  }

  /// Fetches data points submitted by a specific user.
  Future<List<DataPoint>> fetchUserDataPoints(
    String userId, {
    int limit = 50,
  }) async {
    try {
      final List<dynamic> data = await _supabase
          .from('data_points')
          .select()
          .eq('author_id', userId)
          .order('timestamp', ascending: false)
          .limit(limit);

      return data
          .map((json) => DataPoint.fromJson(Map<String, dynamic>.from(json as Map)))
          .toList();
    } catch (_) {
      return [];
    }
  }

  /// Fetches exact user rank & total contribution count (not capped at 50).
  Future<UserStats?> fetchUserStats(String userId) async {
    try {
      final dynamic rpcRes = await _supabase.rpc(
        'get_user_stats',
        params: {'p_user_id': userId},
      );
      if (rpcRes is Map) {
        return UserStats.fromJson(Map<String, dynamic>.from(rpcRes));
      }
    } catch (_) {
      // Fallback to direct count if RPC is not deployed yet
    }

    try {
      final countResponse = await _supabase
          .from('data_points')
          .select('id')
          .eq('author_id', userId)
          .count(CountOption.exact);

      final userRow = await _supabase
          .from('users')
          .select('points')
          .eq('id', userId)
          .maybeSingle();

      return UserStats(
        rank: 0,
        totalUsers: 0,
        points: (userRow?['points'] as num?)?.toInt() ?? 0,
        contributionCount: countResponse.count,
      );
    } catch (_) {
      return null;
    }
  }

  /// Great-circle Haversine distance in kilometers between two coordinates.
  static double haversineDistanceKm(
    double lat1,
    double lng1,
    double lat2,
    double lng2,
  ) {
    const earthRadiusKm = 6371.0;
    final dLat = _toRad(lat2 - lat1);
    final dLng = _toRad(lng2 - lng1);
    final a = sin(dLat / 2) * sin(dLat / 2) +
        cos(_toRad(lat1)) * cos(_toRad(lat2)) * sin(dLng / 2) * sin(dLng / 2);
    final c = 2 * atan2(sqrt(a), sqrt(1 - a));
    return earthRadiusKm * c;
  }

  static double _toRad(double deg) => deg * pi / 180.0;
}
