import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme/app_colors.dart';
import '../models/claim_model.dart';
import '../providers/claim_provider.dart';
import 'ngo_ui.dart';
import 'rating_stars.dart';

/// Post-pickup rating form shown on completed claim details.
///
/// The server decides whether the signed-in participant may rate through
/// [ClaimModel.canRate]; once rated, the card switches to a read-only summary.
class ClaimRatingCard extends ConsumerStatefulWidget {
  const ClaimRatingCard({
    super.key,
    required this.claim,
  });

  final ClaimModel claim;

  @override
  ConsumerState<ClaimRatingCard> createState() =>
      _ClaimRatingCardState();
}

class _ClaimRatingCardState
    extends ConsumerState<ClaimRatingCard> {
  final TextEditingController _commentController =
      TextEditingController();

  int _selectedScore = 0;
  int? _submittedScore;
  String? _submittedComment;

  @override
  void dispose() {
    _commentController.dispose();
    super.dispose();
  }

  int? get _ratingScore =>
      _submittedScore ?? widget.claim.myRatingScore;

  String? get _ratingComment =>
      _submittedComment ?? widget.claim.myRatingComment;

  Future<void> _submit() async {
    final claimId = widget.claim.id;

    if (claimId == null || claimId.isEmpty || _selectedScore == 0) {
      return;
    }

    final comment = _commentController.text.trim();

    final success = await ref
        .read(claimProvider.notifier)
        .rateClaim(
          claimId: claimId,
          score: _selectedScore,
          comment: comment,
        );

    if (!mounted) return;

    if (success) {
      setState(() {
        _submittedScore = _selectedScore;
        _submittedComment =
            comment.isEmpty ? null : comment;
      });

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Thanks for rating this pickup.'),
        ),
      );
    } else {
      final error = ref.read(claimProvider).error;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            error ?? 'Could not save your rating.',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final score = _ratingScore;

    if (score == null && !widget.claim.canRate) {
      return const SizedBox.shrink();
    }

    final isSubmitting =
        ref.watch(claimProvider).isSubmitting;

    return NgoSectionCard(
      title: score != null ? 'Your rating' : 'Rate this pickup',
      children: score != null
          ? _buildRatedContent(score)
          : _buildFormContent(isSubmitting),
    );
  }

  List<Widget> _buildRatedContent(int score) {
    final comment = _ratingComment;

    return [
      Row(
        children: [
          RatingStars(
            rating: score.toDouble(),
            size: 24,
          ),
          const SizedBox(width: 10),
          Text(
            '$score.0',
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: AppColors.ink,
            ),
          ),
        ],
      ),
      if (comment != null && comment.trim().isNotEmpty) ...[
        const SizedBox(height: 10),
        Text(
          comment,
          style: const TextStyle(
            fontSize: 13.5,
            height: 1.5,
            color: AppColors.muted,
          ),
        ),
      ],
    ];
  }

  List<Widget> _buildFormContent(bool isSubmitting) {
    return [
      const Text(
        'How was the handover? Your rating helps other '
        'organisations know what to expect.',
        style: TextStyle(
          fontSize: 13.5,
          height: 1.5,
          color: AppColors.muted,
        ),
      ),
      const SizedBox(height: 12),
      Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: List.generate(5, (index) {
          final star = index + 1;
          final selected = star <= _selectedScore;

          return IconButton(
            onPressed: isSubmitting
                ? null
                : () => setState(() {
                      _selectedScore = star;
                    }),
            tooltip: '$star star${star == 1 ? '' : 's'}',
            padding: const EdgeInsets.symmetric(horizontal: 4),
            constraints: const BoxConstraints(),
            visualDensity: VisualDensity.compact,
            icon: Icon(
              selected
                  ? Icons.star_rounded
                  : Icons.star_border_rounded,
              size: 34,
              color: selected ? AppColors.gold : AppColors.muted,
            ),
          );
        }),
      ),
      const SizedBox(height: 10),
      TextField(
        controller: _commentController,
        maxLength: 500,
        maxLines: 3,
        enabled: !isSubmitting,
        decoration: InputDecoration(
          hintText: 'Optional comment',
          filled: true,
          fillColor: AppColors.mist,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(
              color: AppColors.outline,
            ),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(
              color: AppColors.outline,
            ),
          ),
        ),
      ),
      const SizedBox(height: 6),
      SizedBox(
        width: double.infinity,
        height: 48,
        child: FilledButton(
          onPressed: _selectedScore == 0 || isSubmitting
              ? null
              : _submit,
          child: isSubmitting
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.2,
                    color: Colors.white,
                  ),
                )
              : const Text('Submit rating'),
        ),
      ),
    ];
  }
}
