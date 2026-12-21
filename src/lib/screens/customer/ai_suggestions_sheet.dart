import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/app_services.dart';
import '../../models/suggestion.dart';
import '../../providers/ai_suggestions_provider.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_text.dart';
import '../../widgets/vanq_widgets.dart';

/// UI-05 AI suggestions (bottom sheet, FR-AI-01). Returns the picked place name.
///
/// Opens with no trip type selected; a request is sent only when "Get suggestions" is tapped (AC2).
/// Any failure shows a banner and the popular places (SDS Table 6.4).
Future<String?> showAiSuggestionsSheet(
  BuildContext context, {
  String area = 'Kuching',
  int days = 3,
  int groupSize = 8,
}) {
  final services = context.read<AppServices>();
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: const Color(0x660E1726),
    builder: (_) => ChangeNotifierProvider(
      create: (_) => AiSuggestionsProvider(services.ai, services.places)..init(),
      child: AiSuggestionsSheet(area: area, days: days, groupSize: groupSize),
    ),
  );
}

class AiSuggestionsSheet extends StatefulWidget {
  const AiSuggestionsSheet({super.key, required this.area, required this.days, required this.groupSize});
  final String area;
  final int days;
  final int groupSize;

  static const disclaimer = 'AI-generated suggestions. Please verify details before travelling.';

  /// Areas the AI accepts (the destinations table's areas, seed.sql); the caller's area is added if missing.
  static const areas = ['Kuching', 'Samarahan', 'Bau', 'Lundu', 'Serian', 'Simunjan', 'Sri Aman'];

  @override
  State<AiSuggestionsSheet> createState() => _AiSuggestionsSheetState();
}

class _AiSuggestionsSheetState extends State<AiSuggestionsSheet> {
  // Starts from the booking form's values; the tourist can adjust them here before asking (FR-AI-01 inputs).
  late String area = widget.area;
  late int days = widget.days;
  late int groupSize = widget.groupSize;

  @override
  void didUpdateWidget(AiSuggestionsSheet old) {
    super.didUpdateWidget(old);
    if (old.area != widget.area || old.days != widget.days || old.groupSize != widget.groupSize) {
      area = widget.area;
      days = widget.days;
      groupSize = widget.groupSize;
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.watch<AiSuggestionsProvider>();
    final height = MediaQuery.sizeOf(context).height;
    void fetch() => p.fetch(area: area, days: days, groupSize: groupSize);
    final areas = [if (!AiSuggestionsSheet.areas.contains(widget.area)) widget.area, ...AiSuggestionsSheet.areas];
    final showingAi = p.status == AiStatus.success;
    return Container(
      constraints: BoxConstraints(maxHeight: height * 0.88),
      decoration: const BoxDecoration(
        color: AppColors.bgScreen,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 5,
                  decoration: BoxDecoration(color: AppColors.border, borderRadius: BorderRadius.circular(3)),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Place ideas for your trip', style: AppText.title()),
                        const SizedBox(height: 4),
                        Text('$area area · $days ${days == 1 ? 'day' : 'days'} · $groupSize ${groupSize == 1 ? 'person' : 'people'}',
                            style: AppText.caption()),
                      ],
                    ),
                  ),
                  InkResponse(
                    onTap: () => Navigator.pop(context),
                    child: const Icon(Icons.close_rounded, size: 24, color: AppColors.textSecondary),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              if (!p.consentGiven) ...[
                _ConsentCard(onAccept: p.acceptConsent),
                const SizedBox(height: 16),
              ] else ...[
                Text('Trip type', style: AppText.label()),
                const SizedBox(height: 8),
                ChipGroup(options: SuggestionRequest.tripTypes, selected: p.tripType, onSelected: p.selectTripType),
                if (p.inputError != null) ...[
                  const SizedBox(height: 8),
                  Text(p.inputError!, style: AppText.caption(color: AppColors.pendingText)),
                ],
                const SizedBox(height: 16),
                Text('Trip details', style: AppText.label()),
                const SizedBox(height: 8),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      child: DropdownButton<String>(
                        key: const Key('ai-area'),
                        value: area,
                        isExpanded: true,
                        underline: const SizedBox.shrink(),
                        style: AppText.body(),
                        items: [for (final a in areas) DropdownMenuItem(value: a, child: Text(a))],
                        onChanged: p.isLoading ? null : (v) => setState(() => area = v ?? area),
                      ),
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        _Stepper(
                          keyPrefix: 'ai-days',
                          value: days,
                          unit: days == 1 ? 'day' : 'days',
                          min: 1,
                          max: 14,
                          enabled: !p.isLoading,
                          onChanged: (v) => setState(() => days = v),
                        ),
                        _Stepper(
                          keyPrefix: 'ai-group',
                          value: groupSize,
                          unit: groupSize == 1 ? 'person' : 'people',
                          min: 1,
                          max: 18,
                          enabled: !p.isLoading,
                          onChanged: (v) => setState(() => groupSize = v),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                VanqButton(
                  label: p.isLoading ? 'Getting suggestions…' : 'Get suggestions',
                  onPressed: p.isLoading ? null : fetch,
                ),
                const SizedBox(height: 16),
              ],
              if (p.bannerMessage != null) ...[
                _AiErrorBanner(message: p.bannerMessage!, onRetry: p.showRetry ? fetch : null),
                const SizedBox(height: 16),
              ],
              if (p.isLoading)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 48),
                  child: Center(child: CircularProgressIndicator(color: AppColors.brandPrimary)),
                )
              else if (p.results.isNotEmpty) ...[
                Row(
                  children: [
                    const Icon(Icons.auto_awesome_outlined, size: 18, color: AppColors.brandPrimary),
                    const SizedBox(width: 6),
                    Text(showingAi ? 'AI suggestions' : 'Popular places',
                        style: AppText.label(color: AppColors.brandPrimary)),
                  ],
                ),
                const SizedBox(height: 16),
                for (var i = 0; i < p.results.length; i++) ...[
                  if (i > 0) const SizedBox(height: 12),
                  _AiPlaceCard(
                    number: i + 1,
                    idea: p.results[i],
                    onTap: () => Navigator.pop(context, p.results[i].name),
                  ),
                ],
              ],
              if (showingAi) ...[
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(color: AppColors.borderSoft, borderRadius: BorderRadius.circular(12)),
                  child: Row(
                    children: [
                      const Icon(Icons.info_outline_rounded, size: 16, color: AppColors.textSecondary),
                      const SizedBox(width: 8),
                      Expanded(child: Text(AiSuggestionsSheet.disclaimer, style: AppText.caption())),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// First-use notice (NFR-AI-04, SDS 6.5).
class _ConsentCard extends StatelessWidget {
  const _ConsentCard({required this.onAccept});
  final VoidCallback onAccept;

  @override
  Widget build(BuildContext context) {
    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('About AI suggestions', style: AppText.headline()),
          const SizedBox(height: 8),
          Text(
            'To suggest places, VanQ sends only your trip type, area, number of days and group size to an '
            'AI service. Your name, contact details and documents are never sent.',
            style: AppText.body(color: AppColors.textSecondary),
          ),
          const SizedBox(height: 12),
          VanqButton(label: 'Accept', onPressed: onAccept),
          const SizedBox(height: 8),
          Text('Until then, popular places are shown below.', style: AppText.caption()),
        ],
      ),
    );
  }
}

/// "AI Place Card" – numbered suggestion (FR-AI-01).
class _AiPlaceCard extends StatelessWidget {
  const _AiPlaceCard({required this.number, required this.idea, required this.onTap});
  final int number;
  final PlaceSuggestion idea;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SurfaceCard(
      onTap: onTap,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: const BoxDecoration(
              color: AppColors.brandAccent,
              shape: BoxShape.circle,
            ),
            alignment: Alignment.center,
            child: Text('$number', style: AppText.label(color: AppColors.brandPrimary)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(idea.name, style: AppText.headline()),
                const SizedBox(height: 4),
                Text(idea.category, style: AppText.caption(color: AppColors.brandPrimary)),
                const SizedBox(height: 4),
                Text(idea.reason, style: AppText.body(color: AppColors.textSecondary)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _AiErrorBanner extends StatelessWidget {
  const _AiErrorBanner({required this.message, this.onRetry});
  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.pendingBg,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          const Icon(Icons.error_outline_rounded, size: 18, color: AppColors.pendingText),
          const SizedBox(width: 10),
          Expanded(
            child: Text(message, style: AppText.caption(color: AppColors.pendingText)),
          ),
          if (onRetry != null) ...[
            const SizedBox(width: 10),
            PillAction(label: 'Retry', icon: Icons.refresh_rounded, onTap: onRetry),
          ],
        ],
      ),
    );
  }
}

/// Compact minus / value / plus control for days and group size.
class _Stepper extends StatelessWidget {
  const _Stepper({
    required this.keyPrefix,
    required this.value,
    required this.unit,
    required this.min,
    required this.max,
    required this.enabled,
    required this.onChanged,
  });
  final String keyPrefix;
  final int value;
  final String unit;
  final int min;
  final int max;
  final bool enabled;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          key: Key('$keyPrefix-minus'),
          visualDensity: VisualDensity.compact,
          icon: const Icon(Icons.remove_circle_outline_rounded, size: 20),
          onPressed: enabled && value > min ? () => onChanged(value - 1) : null,
        ),
        Text('$value $unit', style: AppText.caption()),
        IconButton(
          key: Key('$keyPrefix-plus'),
          visualDensity: VisualDensity.compact,
          icon: const Icon(Icons.add_circle_outline_rounded, size: 20),
          onPressed: enabled && value < max ? () => onChanged(value + 1) : null,
        ),
      ],
    );
  }
}
