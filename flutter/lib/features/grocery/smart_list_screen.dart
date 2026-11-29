import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/haptics.dart';
import '../../core/localization/strings.dart';
import '../../core/network/api_client.dart';
import '../../core/widgets/app_image.dart';
import '../../core/widgets/top_banner.dart';
import '../menu/cart_controller.dart';
import '../stores/domain/menu.dart';
import '../stores/presentation/store_avatar.dart';
import 'grocery_theme.dart';
import 'grocery_widgets.dart';
import 'smart_list_repository.dart';

/// ============================================================================
/// THE SMART SHOPPING LIST
///
/// Type (or paste) the whole list once — "حليب المراعي 2 لتر، رز أبو كاس 5
/// كيلو، 3 علب تونة…" — and get back one row per product with the store's
/// matches, pre-ticked only when the match is exact and in stock. The
/// customer reviews, swaps an option, fixes quantities, then adds everything
/// to the ORDINARY cart in one tap; checkout is unchanged.
///
/// Same visual language as the rest of the grocery template (Gr tokens).
/// ============================================================================

const smartListMaxChars = 2000;

enum _Phase { input, loading, results }

/// The customer's decision for one requested product.
class _Pick {
  _Pick({required this.item, required this.quantity, required this.selected});

  MenuItem? item;
  int quantity;
  bool selected;

  bool get addable => item != null && item!.isOrderable;
}

class SmartListScreen extends ConsumerStatefulWidget {
  const SmartListScreen({super.key, required this.token});

  final String token;

  @override
  ConsumerState<SmartListScreen> createState() => _SmartListScreenState();
}

class _SmartListScreenState extends ConsumerState<SmartListScreen> {
  final _controller = TextEditingController();
  _Phase _phase = _Phase.input;
  SmartListResult? _result;
  String? _error;
  final Map<int, _Pick> _picks = {};

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final s = Strings.of(context);
    final text = _controller.text.trim();
    if (text.isEmpty) {
      setState(() => _error = s.smartListEmptyInput);
      return;
    }
    if (text.length > smartListMaxChars) {
      setState(() => _error = s.smartListTooLongInput);
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _phase = _Phase.loading;
      _error = null;
    });
    try {
      final result = await ref.read(smartListRepositoryProvider).analyse(widget.token, text);
      if (!mounted) return;
      _picks
        ..clear()
        ..addAll(_initialPicks(result));
      setState(() {
        _result = result;
        _phase = _Phase.results;
      });
    } catch (e) {
      if (!mounted) return;
      final failure = ApiFailure.from(e);
      setState(() {
        _phase = _Phase.input;
        _error = failure.fromServer ? failure.message : s.smartListFailed;
      });
    }
  }

  /// Exact, in-stock matches start ticked; anything less waits for the customer.
  Map<int, _Pick> _initialPicks(SmartListResult result) {
    final picks = <int, _Pick>{};
    for (final entry in result.entries) {
      MenuItem? chosen;
      if (entry.suggestedItemId != null) {
        chosen = entry.matches.where((m) => m.item.id == entry.suggestedItemId).firstOrNull?.item;
      }
      chosen ??= entry.matches.where((m) => m.item.isOrderable).firstOrNull?.item;
      // A sold-out exact match stays the shown product (never silently swapped
      // for another brand); the alternatives wait in the strip for a tap.
      chosen ??= entry.matches.firstOrNull?.item;
      chosen ??= entry.alternatives.where((a) => a.item.isOrderable).firstOrNull?.item;
      picks[entry.index] = _Pick(
        item: chosen,
        quantity: entry.request.quantity,
        selected: entry.suggestedItemId != null && chosen?.id == entry.suggestedItemId,
      );
    }
    return picks;
  }

  List<_Pick> get _selectedPicks => _picks.values.where((p) => p.selected && p.addable).toList();

  double get _selectedTotal => _selectedPicks.fold(0, (sum, p) => sum + p.item!.price * p.quantity);

  void _setAll(bool selected) => setState(() {
        for (final p in _picks.values) {
          if (p.addable) p.selected = selected;
        }
      });

  void _addSelected() {
    final s = Strings.of(context);
    final picks = _selectedPicks;
    if (picks.isEmpty) return;
    final cart = ref.read(cartProvider.notifier);
    for (final p in picks) {
      cart.add(widget.token, CartLine(item: p.item!, selectedOptionIds: const {}, quantity: p.quantity));
    }
    AppHaptics.addedToCart();
    // A top notification (the app's confirmation style), not a floating
    // snackbar: the cart's checkout bar sits at the bottom and must stay clear.
    showTopBanner(context, title: s.smartListAdded(picks.length), message: s.smartListAddedHint, accent: Gr.primary);
    // Replace this screen with the cart (its job is done), so the stack reads
    // storefront → cart → order exactly like a normal checkout, and "back"
    // from the placed order lands on the storefront, never on a stale list.
    context.pushReplacement('/s/${widget.token}/cart');
  }

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    final top = MediaQuery.paddingOf(context).top;
    final result = _result;
    final showBar = _phase == _Phase.results && result != null;

    return Scaffold(
      backgroundColor: Gr.bg,
      body: Stack(
        children: [
          CustomScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            slivers: [
              SliverPadding(
                padding: EdgeInsets.fromLTRB(Gr.pageX, top + 4, Gr.pageX, showBar ? 170 : 40),
                sliver: SliverList.list(children: [
                  _Header(
                    title: s.smartListTitle,
                    onBack: () => context.canPop() ? context.pop() : context.go('/s/${widget.token}'),
                    action: showBar ? s.smartListEditList : null,
                    onAction: () => setState(() => _phase = _Phase.input),
                  ),
                  const SizedBox(height: 18),
                  if (_phase == _Phase.input) ..._inputSection(s),
                  if (_phase == _Phase.loading) _LoadingCard(text: s.smartListWorking),
                  if (showBar) ..._resultSections(s, result),
                ]),
              ),
            ],
          ),
          if (showBar)
            Align(
              alignment: Alignment.bottomCenter,
              child: _ActionBar(
                selected: _selectedPicks.length,
                selectable: _picks.values.where((p) => p.addable).length,
                total: _selectedTotal,
                s: s,
                onSelectAll: () => _setAll(true),
                onClear: () => _setAll(false),
                onAdd: _selectedPicks.isEmpty ? null : _addSelected,
              ),
            ),
        ],
      ),
    );
  }

  List<Widget> _inputSection(Strings s) => [
        Text(s.smartListEntryTitle, style: Gr.text(16, weight: 700)),
        const SizedBox(height: 4),
        Text(s.smartListEntrySubtitle, style: Gr.text(13, color: Gr.ink2)),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          decoration: BoxDecoration(
            color: Gr.surface,
            borderRadius: BorderRadius.circular(Gr.rCardMinimal),
            boxShadow: Gr.searchShadow,
            border: Border.all(color: _error != null ? Gr.red : Colors.transparent, width: 1.5),
          ),
          child: ValueListenableBuilder<TextEditingValue>(
            valueListenable: _controller,
            builder: (_, value, _) => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  key: const ValueKey('smart-list-input'),
                  controller: _controller,
                  minLines: 6,
                  maxLines: 12,
                  maxLength: smartListMaxChars,
                  textInputAction: TextInputAction.newline,
                  keyboardType: TextInputType.multiline,
                  style: Gr.text(15, height: 1.5),
                  cursorColor: Gr.primary,
                  decoration: InputDecoration(
                    hintText: s.smartListHint,
                    hintStyle: Gr.text(15, color: Gr.ink3, height: 1.5),
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    filled: false,
                    counterText: '',
                    isCollapsed: true,
                  ),
                  onChanged: (_) {
                    if (_error != null) setState(() => _error = null);
                  },
                ),
                const SizedBox(height: 6),
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: Text(
                    '${value.text.length}/$smartListMaxChars',
                    style: Gr.text(11, color: value.text.length > smartListMaxChars ? Gr.red : Gr.ink3),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        Text(s.smartListExample, style: Gr.text(12, color: Gr.ink3, height: 1.5)),
        if (_error != null) ...[
          const SizedBox(height: 10),
          Text(_error!, style: Gr.text(13, weight: 600, color: Gr.red)),
        ],
        const SizedBox(height: 18),
        _PrimaryButton(
          key: const ValueKey('smart-list-submit'),
          label: s.smartListSearch,
          icon: Icons.auto_awesome_rounded,
          onTap: _submit,
        ),
      ];

  List<Widget> _resultSections(Strings s, SmartListResult result) {
    final matched = result.entries.where((e) => e.isMatched).toList();
    final alternative = result.entries.where((e) => e.isAlternativeOnly).toList();
    final missing = result.entries.where((e) => e.isUnavailable || e.isUnmatched).toList();

    Widget section(String title, List<SmartListEntry> entries) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Text(title, style: Gr.text(18, weight: 800, height: 1.25))),
                _Tag(text: '${entries.length}', color: Gr.surface2, textColor: Gr.ink2),
              ],
            ),
            const SizedBox(height: 10),
            for (final e in entries) ...[
              _EntryCard(
                entry: e,
                pick: _picks[e.index]!,
                s: s,
                onToggle: () => setState(() => _picks[e.index]!.selected = !_picks[e.index]!.selected),
                onChoose: (item) => setState(() {
                  final p = _picks[e.index]!;
                  p.item = item;
                  p.selected = item.isOrderable;
                }),
                onQuantity: (q) => setState(() => _picks[e.index]!.quantity = q),
              ),
              const SizedBox(height: 12),
            ],
            const SizedBox(height: 10),
          ],
        );

    return [
      if (result.notice != null) ...[
        _Notice(text: result.notice!),
        const SizedBox(height: 12),
      ],
      Text(
        s.smartListSummary(result.matchedCount, result.alternativeCount, result.missingCount),
        style: Gr.text(13, weight: 600, color: Gr.ink2),
      ),
      const SizedBox(height: 4),
      Text(s.smartListPriceNote, style: Gr.text(11, color: Gr.ink3)),
      const SizedBox(height: 18),
      if (matched.isNotEmpty) section(s.smartListMatched, matched),
      if (alternative.isNotEmpty) section(s.smartListAlternatives, alternative),
      if (missing.isNotEmpty) section(s.smartListUnmatched, missing),
    ];
  }
}

// ---------------------------------------------------------------------------
// Entry point card (home + search screens)
// ---------------------------------------------------------------------------

/// "Type your whole list at once" — the card that opens the smart list.
class SmartListEntryCard extends StatelessWidget {
  const SmartListEntryCard({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    return GestureDetector(
      onTap: () {
        AppHaptics.tick();
        onTap();
      },
      child: Container(
        height: 68,
        padding: const EdgeInsetsDirectional.only(start: 12, end: 14),
        decoration: BoxDecoration(
          color: Gr.primary,
          borderRadius: BorderRadius.circular(20),
          boxShadow: Gr.heroShadow,
        ),
        child: Row(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: const BoxDecoration(color: Gr.lime, shape: BoxShape.circle),
              child: const Icon(Icons.auto_awesome_rounded, color: Gr.onLime, size: 22),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(s.smartListTitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: Gr.text(14, weight: 800, color: Colors.white)),
                  const SizedBox(height: 2),
                  Text(s.smartListEntryTitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: Gr.text(12, color: Colors.white.withValues(alpha: 0.72))),
                ],
              ),
            ),
            const SizedBox(width: 8),
            const GrIcon('arrow_small', size: 18, color: Gr.lime, flipForRtl: true),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Pieces
// ---------------------------------------------------------------------------

class _Header extends StatelessWidget {
  const _Header({required this.title, required this.onBack, this.action, this.onAction});

  final String title;
  final VoidCallback onBack;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        GrCircleButton(icon: 'back', flipForRtl: true, onTap: onBack),
        const SizedBox(width: 12),
        Expanded(child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: Gr.text(20, weight: 800))),
        if (action != null)
          GestureDetector(
            onTap: onAction,
            behavior: HitTestBehavior.opaque,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
              child: Text(action!, style: Gr.text(13, weight: 700, color: Gr.primary)),
            ),
          ),
      ],
    );
  }
}

class _LoadingCard extends StatelessWidget {
  const _LoadingCard({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 24),
      decoration: BoxDecoration(color: Gr.surface, borderRadius: BorderRadius.circular(Gr.rCardMinimal), boxShadow: Gr.cardShadow),
      child: Column(
        children: [
          const SizedBox(width: 32, height: 32, child: CircularProgressIndicator(color: Gr.primary, strokeWidth: 3)),
          const SizedBox(height: 18),
          Text(text, textAlign: TextAlign.center, style: Gr.text(14, weight: 600, color: Gr.ink2)),
        ],
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(color: Gr.surface2, borderRadius: BorderRadius.circular(14)),
      child: Row(
        children: [
          const Icon(Icons.info_outline_rounded, size: 18, color: Gr.ink2),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: Gr.text(12, weight: 600, color: Gr.ink2, height: 1.4))),
        ],
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag({required this.text, required this.color, required this.textColor});

  final String text;
  final Color color;
  final Color textColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(Gr.pill)),
      child: Text(text, style: Gr.text(11, weight: 700, color: textColor)),
    );
  }
}

class _PrimaryButton extends StatelessWidget {
  const _PrimaryButton({super.key, required this.label, required this.onTap, this.icon});

  final String label;
  final VoidCallback? onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return Material(
      color: enabled ? Gr.primary : Gr.surface2,
      borderRadius: BorderRadius.circular(Gr.pill),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(Gr.pill),
        child: SizedBox(
          height: 54,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 20, color: enabled ? Gr.lime : Gr.ink3),
                const SizedBox(width: 8),
              ],
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Gr.text(15, weight: 700, color: enabled ? Colors.white : Gr.ink3),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One requested product: tick, the chosen match, other options, quantity.
class _EntryCard extends StatelessWidget {
  const _EntryCard({
    required this.entry,
    required this.pick,
    required this.s,
    required this.onToggle,
    required this.onChoose,
    required this.onQuantity,
  });

  final SmartListEntry entry;
  final _Pick pick;
  final Strings s;
  final VoidCallback onToggle;
  final ValueChanged<MenuItem> onChoose;
  final ValueChanged<int> onQuantity;

  @override
  Widget build(BuildContext context) {
    final item = pick.item;
    final chosen = item == null ? null : entry.candidates.where((c) => c.item.id == item.id).firstOrNull;
    final others = entry.candidates.where((c) => c.item.id != item?.id).toList();

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Gr.surface,
        borderRadius: BorderRadius.circular(20),
        boxShadow: Gr.cardShadow,
        border: Border.all(color: pick.selected ? Gr.primary : Colors.transparent, width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _Check(
                key: ValueKey('smart-check-${entry.index}'),
                checked: pick.selected,
                enabled: pick.addable,
                onTap: onToggle,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  s.smartListRequested(entry.request.label),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Gr.text(13, weight: 600, color: Gr.ink2, height: 1.35),
                ),
              ),
              if (chosen != null) ...[
                const SizedBox(width: 8),
                _candidateTag(chosen),
              ],
            ],
          ),
          if (item != null) ...[
            const SizedBox(height: 10),
            _ChosenRow(
              item: item,
              s: s,
              quantity: pick.quantity,
              onQuantity: pick.addable ? onQuantity : null,
            ),
          ] else ...[
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 34),
              child: Text(s.smartListNoMatch, style: Gr.text(13, color: Gr.ink3)),
            ),
          ],
          if (item != null && !item.isOrderable) ...[
            const SizedBox(height: 6),
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 34),
              child: Text(s.smartListOnlySoldOut, style: Gr.text(12, weight: 600, color: Gr.red)),
            ),
          ],
          if (others.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(s.smartListOtherOptions(others.length), style: Gr.text(12, weight: 700, color: Gr.ink2)),
            const SizedBox(height: 8),
            SizedBox(
              height: 104,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: others.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (_, i) => _OptionCard(
                  candidate: others[i],
                  s: s,
                  onTap: () {
                    AppHaptics.tick();
                    onChoose(others[i].item);
                  },
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _candidateTag(SmartListCandidate c) {
    if (c.isAlternative) return _Tag(text: s.smartListAltReason(c.reason!), color: Gr.surface2, textColor: Gr.ink2);
    if (c.isHigh) return _Tag(text: s.smartListHigh, color: Gr.lime, textColor: Gr.onLime);
    return _Tag(text: s.smartListMedium, color: Gr.surface2, textColor: Gr.ink2);
  }
}

class _Check extends StatelessWidget {
  const _Check({super.key, required this.checked, required this.enabled, required this.onTap});

  final bool checked;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: enabled
          ? () {
              AppHaptics.tick();
              onTap();
            }
          : null,
      behavior: HitTestBehavior.opaque,
      child: Container(
        width: 24,
        height: 24,
        decoration: BoxDecoration(
          color: checked ? Gr.primary : Colors.transparent,
          shape: BoxShape.circle,
          border: Border.all(color: checked ? Gr.primary : (enabled ? Gr.ink3 : Gr.surface2), width: 1.5),
        ),
        child: checked ? const Icon(Icons.check_rounded, size: 16, color: Colors.white) : null,
      ),
    );
  }
}

/// The product currently chosen for a request, with its quantity control.
class _ChosenRow extends StatelessWidget {
  const _ChosenRow({required this.item, required this.s, required this.quantity, required this.onQuantity});

  final MenuItem item;
  final Strings s;
  final int quantity;
  final ValueChanged<int>? onQuantity;

  @override
  Widget build(BuildContext context) {
    final meta = [if (item.brand != null) item.brand!, if ((item.unit ?? '').isNotEmpty) item.unit!].join(' · ');
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Container(
          width: 64,
          height: 64,
          decoration: BoxDecoration(color: Gr.surface2, borderRadius: BorderRadius.circular(14)),
          clipBehavior: Clip.antiAlias,
          child: Opacity(
            opacity: item.isOrderable ? 1 : 0.5,
            child: AppImage(
              url: logoUrlOf(item.image),
              fit: BoxFit.cover,
              placeholderColor: Gr.surface2,
              error: const Center(child: Text('🛒', style: TextStyle(fontSize: 26))),
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(item.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: Gr.text(14, weight: 700, height: 1.3)),
              if (meta.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(meta, maxLines: 1, overflow: TextOverflow.ellipsis, style: Gr.text(12, color: Gr.ink3)),
              ],
              const SizedBox(height: 4),
              Row(
                children: [
                  Text(Gr.price(item.price, s.sar), style: Gr.text(14, weight: 800)),
                  if (item.compareAtPrice != null) ...[
                    const SizedBox(width: 6),
                    Text(item.compareAtPrice!.toStringAsFixed(2), style: Gr.text(11, color: Gr.ink3, decoration: TextDecoration.lineThrough)),
                  ],
                  if (!item.isOrderable) ...[
                    const SizedBox(width: 8),
                    _Tag(text: s.soldOut, color: Gr.red, textColor: Colors.white),
                  ],
                ],
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        if (onQuantity != null) _QuantityStepper(quantity: quantity, onChanged: onQuantity!),
      ],
    );
  }
}

class _QuantityStepper extends StatelessWidget {
  const _QuantityStepper({required this.quantity, required this.onChanged});

  final int quantity;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    Widget btn(IconData icon, VoidCallback? onTap, {Key? key}) => InkWell(
          key: key,
          onTap: onTap == null
              ? null
              : () {
                  AppHaptics.tick();
                  onTap();
                },
          borderRadius: BorderRadius.circular(Gr.pill),
          child: SizedBox(width: 30, height: 34, child: Icon(icon, size: 16, color: onTap == null ? Colors.white38 : Gr.onPrimary)),
        );

    return Material(
      color: Gr.primary,
      borderRadius: BorderRadius.circular(Gr.pill),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          btn(Icons.remove_rounded, quantity > 1 ? () => onChanged(quantity - 1) : null),
          SizedBox(width: 22, child: Center(child: Text('$quantity', style: Gr.text(13, weight: 800, color: Gr.onPrimary)))),
          btn(Icons.add_rounded, quantity < 99 ? () => onChanged(quantity + 1) : null, key: const ValueKey('smart-qty-plus')),
        ],
      ),
    );
  }
}

/// A small card for one of the other candidates; tapping makes it the choice.
class _OptionCard extends StatelessWidget {
  const _OptionCard({required this.candidate, required this.s, required this.onTap});

  final SmartListCandidate candidate;
  final Strings s;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final item = candidate.item;
    final tag = candidate.isAlternative
        ? s.smartListAltReason(candidate.reason!)
        : (candidate.isHigh ? s.smartListHigh : s.smartListMedium);
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 150,
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: Gr.bg,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Gr.line),
        ),
        child: Row(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(color: Gr.surface, borderRadius: BorderRadius.circular(10)),
              clipBehavior: Clip.antiAlias,
              child: AppImage(
                url: logoUrlOf(item.image),
                fit: BoxFit.cover,
                placeholderColor: Gr.surface,
                error: const Center(child: Text('🛒', style: TextStyle(fontSize: 18))),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(item.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: Gr.text(11, weight: 700, height: 1.25)),
                  const SizedBox(height: 2),
                  Text(
                    item.isOrderable ? Gr.price(item.price, s.sar) : s.soldOut,
                    style: Gr.text(11, weight: 700, color: item.isOrderable ? Gr.ink : Gr.red),
                  ),
                  const SizedBox(height: 2),
                  Text(tag, maxLines: 1, overflow: TextOverflow.ellipsis, style: Gr.text(10, weight: 600, color: Gr.ink3)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Select all / total / add — pinned to the bottom of the results.
class _ActionBar extends StatelessWidget {
  const _ActionBar({
    required this.selected,
    required this.selectable,
    required this.total,
    required this.s,
    required this.onSelectAll,
    required this.onClear,
    required this.onAdd,
  });

  final int selected;
  final int selectable;
  final double total;
  final Strings s;
  final VoidCallback onSelectAll;
  final VoidCallback onClear;
  final VoidCallback? onAdd;

  @override
  Widget build(BuildContext context) {
    final allSelected = selectable > 0 && selected == selectable;
    return Container(
      padding: EdgeInsets.fromLTRB(Gr.pageX, 12, Gr.pageX, MediaQuery.paddingOf(context).bottom + 12),
      decoration: BoxDecoration(
        color: Gr.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        boxShadow: Gr.barShadow,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              GestureDetector(
                key: const ValueKey('smart-select-all'),
                onTap: selectable == 0 ? null : (allSelected ? onClear : onSelectAll),
                behavior: HitTestBehavior.opaque,
                child: Row(
                  children: [
                    Icon(allSelected ? Icons.check_box_rounded : Icons.check_box_outline_blank_rounded, size: 20, color: selectable == 0 ? Gr.ink3 : Gr.primary),
                    const SizedBox(width: 6),
                    Text(allSelected ? s.smartListClearAll : s.smartListSelectAll, style: Gr.text(13, weight: 700, color: selectable == 0 ? Gr.ink3 : Gr.primary)),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Flexible(
                      child: Text(
                        s.smartListSelectedCount(selected),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Gr.text(12, color: Gr.ink3),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(Gr.price(total, s.sar), maxLines: 1, style: Gr.text(15, weight: 800)),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          _PrimaryButton(
            key: const ValueKey('smart-add-selected'),
            label: s.smartListAddSelected,
            icon: Icons.shopping_basket_outlined,
            onTap: onAdd,
          ),
        ],
      ),
    );
  }
}
