import 'package:flutter/material.dart';
import 'package:padel/core/constants/app_colors.dart';
import 'package:padel/features/tournaments/presentation/screens/tournaments_screen.dart';

/// Player "Matches" tab: tournaments now, open matches later.
class MatchesHubScreen extends StatelessWidget {
  const MatchesHubScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(
          title: const Text('Matches'),
          automaticallyImplyLeading: false,
          bottom: const TabBar(
            indicatorColor: AppColors.primary,
            indicatorWeight: 3,
            labelColor: Colors.white,
            unselectedLabelColor: AppColors.textBlueGrey,
            labelStyle: TextStyle(fontWeight: FontWeight.w700),
            tabs: [
              Tab(icon: Icon(Icons.emoji_events_rounded), text: 'Tournaments'),
              Tab(icon: Icon(Icons.group_rounded), text: 'Open matches'),
            ],
          ),
        ),
        body: const TabBarView(
          children: [
            TournamentsScreen(embedded: true),
            _OpenMatchesComingSoon(),
          ],
        ),
      ),
    );
  }
}

class _OpenMatchesComingSoon extends StatelessWidget {
  const _OpenMatchesComingSoon();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: EdgeInsets.fromLTRB(32, 32, 32, 32 + MediaQuery.paddingOf(context).bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 88,
              height: 88,
              decoration: BoxDecoration(color: AppColors.secondary.withValues(alpha: 0.1), shape: BoxShape.circle),
              child: const Icon(Icons.group_rounded, size: 42, color: AppColors.secondary),
            ),
            const SizedBox(height: 18),
            Text('Open matches are coming soon', textAlign: TextAlign.center, style: Theme.of(context).textTheme.headlineMedium),
            const SizedBox(height: 8),
            Text(
              'Soon you\'ll be able to join games with other players at your level.',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ],
        ),
      ),
    );
  }
}
