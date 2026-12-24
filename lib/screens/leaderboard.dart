import 'package:ecosense/models/user.dart';
import 'package:ecosense/providers/auth_provider.dart';
import 'package:ecosense/services/data_service.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

class LeaderboardScreen extends StatefulWidget {
  const LeaderboardScreen({super.key});

  @override
  State<LeaderboardScreen> createState() => _LeaderboardScreenState();
}

class _LeaderboardScreenState extends State<LeaderboardScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  final DataService _dataService = DataService();

  List<UserProfile> _allTimeUsers = [];
  List<UserProfile> _weeklyUsers = [];
  bool _isLoading = true;
  String _errorMessage = '';

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _loadLeaderboards();
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _loadLeaderboards() async {
    setState(() {
      _isLoading = true;
      _errorMessage = '';
    });

    try {
      final results = await Future.wait([
        _dataService.fetchLeaderboard(limit: 50),
        _dataService.fetchRecentLeaderboard(days: 7, limit: 50),
      ]);
      if (!mounted) return;
      setState(() {
        _allTimeUsers = results[0];
        _weeklyUsers = results[1];
        _isLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = 'Failed to load leaderboard. Pull to retry.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final currentUserId = context.watch<AuthProvider>().user?.id;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Leaderboard'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            tooltip: 'Refresh',
            onPressed: _loadLeaderboards,
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          tabs: const [
            Tab(text: 'All-Time'),
            Tab(text: 'Last 7 Days'),
          ],
        ),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _errorMessage.isNotEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _errorMessage,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                        const SizedBox(height: 12),
                        FilledButton(
                          onPressed: _loadLeaderboards,
                          child: const Text('Retry'),
                        ),
                      ],
                    ),
                  ),
                )
              : TabBarView(
                  controller: _tabController,
                  children: [
                    _buildBoardList(_allTimeUsers, currentUserId),
                    _buildBoardList(_weeklyUsers, currentUserId),
                  ],
                ),
    );
  }

  /// Computes standard competition ranks (1, 2, 2, 4...) matching PostgreSQL RANK().
  List<int> _computeCompetitionRanks(List<UserProfile> users) {
    final ranks = <int>[];
    for (int i = 0; i < users.length; i++) {
      if (i > 0 && users[i].points == users[i - 1].points) {
        ranks.add(ranks[i - 1]);
      } else {
        ranks.add(i + 1);
      }
    }
    return ranks;
  }

  Widget _buildBoardList(List<UserProfile> users, String? currentUserId) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    if (users.isEmpty) {
      return RefreshIndicator(
        onRefresh: _loadLeaderboards,
        child: ListView(
          children: [
            const SizedBox(height: 120),
            Icon(
              Icons.emoji_events_outlined,
              size: 56,
              color: colors.onSurfaceVariant,
            ),
            const SizedBox(height: 12),
            const Center(
              child: Text(
                'No leaderboard activity yet',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
              ),
            ),
            const SizedBox(height: 4),
            Center(
              child: Text(
                'Start scanning to climb the community ranks!',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
      );
    }

    final ranks = _computeCompetitionRanks(users);
    final currentIndex =
        users.indexWhere((u) => currentUserId != null && u.userId == currentUserId);
    final topThree = users.take(3).toList();
    final rest = users.length > 3 ? users.sublist(3) : <UserProfile>[];

    return RefreshIndicator(
      onRefresh: _loadLeaderboards,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // --- Current User Highlight ---
          if (currentIndex != -1) ...[
            Card(
              color: colors.primaryContainer,
              child: ListTile(
                leading: CircleAvatar(
                  backgroundColor: colors.primary,
                  foregroundColor: colors.onPrimary,
                  child: Text(
                    '#${ranks[currentIndex]}',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
                title: Text(
                  'Your Standing (${users[currentIndex].name})',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: colors.onPrimaryContainer,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  '${users[currentIndex].points} EcoPoints',
                  style: TextStyle(color: colors.onPrimaryContainer),
                ),
              ),
            ),
            const SizedBox(height: 16),
          ],

          // --- Top 3 Podium ---
          _buildPodium(topThree, ranks, currentUserId),
          const SizedBox(height: 16),

          // --- Remaining Ranks ---
          ...List.generate(rest.length, (i) {
            final rank = ranks[i + 3];
            final user = rest[i];
            final isMe = currentUserId != null && user.userId == currentUserId;
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Card(
                color: isMe
                    ? colors.primaryContainer.withValues(alpha: 0.45)
                    : null,
                child: ListTile(
                  leading: SizedBox(
                    width: 36,
                    child: Center(
                      child: Text(
                        '#$rank',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
                  title: Text(
                    user.name,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text('${user.points} EcoPoints'),
                  trailing: CircleAvatar(
                    radius: 18,
                    backgroundColor: colors.secondaryContainer,
                    backgroundImage:
                        (user.photoUrl != null && user.photoUrl!.isNotEmpty)
                            ? NetworkImage(user.photoUrl!)
                            : null,
                    child: (user.photoUrl == null || user.photoUrl!.isEmpty)
                        ? Text(
                            user.initials,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: colors.onSecondaryContainer,
                            ),
                          )
                        : null,
                  ),
                ),
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _buildPodium(
    List<UserProfile> topThree,
    List<int> ranks,
    String? currentUserId,
  ) {
    final slots =
        <({UserProfile user, int rank, Color medalColor, double height})>[];
    if (topThree.length >= 2) {
      slots.add((
        user: topThree[1],
        rank: ranks[1],
        medalColor: const Color(0xFF90A4AE),
        height: 144,
      ));
    }
    if (topThree.isNotEmpty) {
      slots.add((
        user: topThree[0],
        rank: ranks[0],
        medalColor: const Color(0xFFFFA000),
        height: 168,
      ));
    }
    if (topThree.length >= 3) {
      slots.add((
        user: topThree[2],
        rank: ranks[2],
        medalColor: const Color(0xFF8D6E63),
        height: 134,
      ));
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: slots.map((slot) {
        final isMe =
            currentUserId != null && slot.user.userId == currentUserId;
        return Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Card(
              color: isMe
                  ? Theme.of(context)
                      .colorScheme
                      .primaryContainer
                      .withValues(alpha: 0.5)
                  : null,
              child: Container(
                height: slot.height,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.workspace_premium_rounded,
                      color: slot.medalColor,
                      size: slot.rank == 1 ? 30 : 24,
                    ),
                    const SizedBox(height: 6),
                    CircleAvatar(
                      radius: slot.rank == 1 ? 22 : 18,
                      backgroundColor: slot.medalColor.withValues(alpha: 0.2),
                      backgroundImage: (slot.user.photoUrl != null &&
                              slot.user.photoUrl!.isNotEmpty)
                          ? NetworkImage(slot.user.photoUrl!)
                          : null,
                      child: (slot.user.photoUrl == null ||
                              slot.user.photoUrl!.isEmpty)
                          ? Text(
                              slot.user.initials,
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                color: slot.medalColor,
                              ),
                            )
                          : null,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      slot.user.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 12,
                      ),
                    ),
                    Text(
                      '${slot.user.points} pts',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: slot.medalColor,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      }).toList(),
    );
  }
}
