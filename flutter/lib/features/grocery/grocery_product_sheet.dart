import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/haptics.dart';
import '../../core/localization/strings.dart';
import '../../core/widgets/app_image.dart';
import '../menu/cart_controller.dart';
import '../menu/item_sheet.dart';
import '../stores/data/product_feed.dart';
import '../stores/domain/menu.dart';
import '../stores/presentation/store_avatar.dart';
import 'grocery_theme.dart';

/// ============================================================================
/// PRODUCT DETAILS — Figma "Supermarket – Product Details (Bottom Sheet)"
/// (node 105:900 in the owner's file).
///
///   ╭──────────────────────────────╮  ← white sheet, 32pt top radius, grabber
///   │ ⊗  [ soft card · lime glow ] │     image card: ≥176pt, grows to fill
///   │ 1.4 لتر               [المراعي]│  ← brand pill (end), unit (start)
///   │ المراعي عصير برتقال…         │     19 extrabold
///   │ [متوفر]        11.50  9.95 ر.س│  ← price row + stock pill
///   │ عرض التفاصيل الكاملة ›        │  ← expands the description
///   │ ──────────────────────────── │
///   │ منتجات مشابهة        عرض الكل│  ← same category, mini cards
///   │ [ + 1 − ] [ 🛍 أضف للسلة 9.95]│  ← pinned bottom bar
///   ╰──────────────────────────────╯
///
/// The design's rating and favourite controls are not built (ratings are
/// out of scope by the owner's standing rule; there is no favourites
/// feature). A product with option groups keeps the restaurant sheet, which
/// is the only one that can collect the choices.
/// ============================================================================
Future<void> showGroceryProductSheet(BuildContext context, {required String token, required MenuItem item}) {
  if (item.optionGroups.isNotEmpty) {
    return showItemSheet(context, storeToken: token, item: item, brand: Gr.primary);
  }
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    clipBehavior: Clip.antiAlias,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(32))),
    builder: (_) => FractionallySizedBox(
      heightFactor: 0.86,
      child: _ProductSheet(token: token, item: item),
    ),
  );
}

class _ProductSheet extends ConsumerStatefulWidget {
  const _ProductSheet({required this.token, required this.item});

  final String token;
  final MenuItem item;

  @override
  ConsumerState<_ProductSheet> createState() => _ProductSheetState();
}

class _ProductSheetState extends ConsumerState<_ProductSheet> {
  static const _padTop = 13.0;
  static const _padBottom = 16.0;
  static const _imageMin = 176.0; // the design's card height
  static const _imageMax = 460.0;

  int _quantity = 1;
  bool _expanded = false;

  /// The rows under the image, measured so the image can fill the rest.
  final _rowsKey = GlobalKey();
  double? _rowsHeight;

  MenuItem get item => widget.item;

  void _measureRows() {
    if (!mounted) return;
    final height = _rowsKey.currentContext?.size?.height;
    if (height != null && (_rowsHeight == null || (height - _rowsHeight!).abs() > 0.5)) {
      setState(() => _rowsHeight = height);
    }
  }

  void _add() {
    ref.read(cartProvider.notifier).add(widget.token, CartLine(item: item, selectedOptionIds: const {}, quantity: _quantity));
    AppHaptics.addedToCart();
    Navigator.of(context).pop();
  }

  void _addOther(MenuItem other) {
    ref.read(cartProvider.notifier).add(widget.token, CartLine(item: other, selectedOptionIds: const {}, quantity: 1));
    AppHaptics.addedToCart();
  }

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    final description = (item.description ?? '').trim();
    final orderable = item.isOrderable;

    // Whatever height the fixed rows leave over goes to the image card (at
    // least the design's 176pt), so the photo grows instead of leaving a
    // blank strip under the similar products. Taller content still scrolls.
    final rows = <Widget>[
      const SizedBox(height: 14),
      // Brand pill at the end, the pack size at the start.
      Row(
        children: [
          if (item.brand != null && item.brand!.isNotEmpty)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
              decoration: BoxDecoration(color: Gr.surface2, borderRadius: BorderRadius.circular(Gr.pill)),
              child: Text(item.brand!, style: Gr.text(11, weight: 700, color: Gr.primary)),
            ),
          const Spacer(),
          if (item.unit != null && item.unit!.isNotEmpty) Text(item.unit!, style: Gr.text(12, color: Gr.ink3)),
        ],
      ),
      const SizedBox(height: 4),
      Text(item.name, style: Gr.text(19, weight: 800, height: 1.3)),
      const SizedBox(height: 10),
      Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(item.price.toStringAsFixed(2), style: Gr.text(26, weight: 800, color: Gr.primary, height: 1.1)),
          const SizedBox(width: 3),
          Padding(
            padding: const EdgeInsets.only(bottom: 3),
            child: Text(s.sar, style: Gr.text(12, weight: 700, color: Gr.primary)),
          ),
          if (item.hasDiscount && item.compareAtPrice != null) ...[
            const SizedBox(width: 8),
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                item.compareAtPrice!.toStringAsFixed(2),
                style: Gr.text(13, color: Gr.ink3, decoration: TextDecoration.lineThrough),
              ),
            ),
          ],
          const Spacer(),
          _StockPill(inStock: orderable, s: s),
        ],
      ),
      if (description.isNotEmpty) ...[
        const SizedBox(height: 14),
        if (_expanded) ...[Text(description, style: Gr.text(13, color: Gr.ink2, height: 1.7)), const SizedBox(height: 6)],
        _LinkRow(
          label: _expanded ? s.groceryHideDetails : s.groceryFullDetails,
          weight: 700,
          onTap: () => setState(() => _expanded = !_expanded),
        ),
      ],
      const SizedBox(height: 14),
      Divider(height: 1, thickness: 1, color: Gr.ink3.withValues(alpha: 0.15)),
      const SizedBox(height: 14),
      if (item.categoryId != null)
        _Similar(
          token: widget.token,
          item: item,
          s: s,
          onAdd: _addOther,
          onOpen: (other) {
            Navigator.of(context).pop();
            showGroceryProductSheet(context, token: widget.token, item: other);
          },
          onSeeAll: () {
            Navigator.of(context).pop();
            context.push('/s/${widget.token}/category/${item.categoryId}');
          },
        ),
    ];

    return Column(
      children: [
        const SizedBox(height: 10),
        Container(
          width: 40,
          height: 5,
          decoration: BoxDecoration(color: Gr.ink3.withValues(alpha: 0.35), borderRadius: BorderRadius.circular(3)),
        ),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              // The rows below the image are measured after each frame; the
              // image card takes whatever the viewport has left (≥ 176).
              WidgetsBinding.instance.addPostFrameCallback((_) => _measureRows());
              final spare = constraints.maxHeight - _padTop - _padBottom - (_rowsHeight ?? double.infinity);
              final imageHeight = spare.isFinite ? spare.clamp(_imageMin, _imageMax).toDouble() : _imageMin;
              return ListView(
                padding: const EdgeInsets.fromLTRB(Gr.pageX, _padTop, Gr.pageX, _padBottom),
                children: [
                  AnimatedSize(
                    duration: const Duration(milliseconds: 180),
                    alignment: Alignment.topCenter,
                    child: SizedBox(
                      height: imageHeight,
                      child: _ImageCard(item: item, s: s, onClose: () => Navigator.of(context).pop()),
                    ),
                  ),
                  Column(key: _rowsKey, crossAxisAlignment: CrossAxisAlignment.stretch, children: rows),
                ],
              );
            },
          ),
        ),
        _BottomBar(
          quantity: _quantity,
          total: item.price * _quantity,
          enabled: orderable,
          s: s,
          onChanged: (q) => setState(() => _quantity = q),
          onAdd: _add,
        ),
      ],
    );
  }
}

/// The 176pt soft card: lime glow behind the photo, close at the top-start,
/// discount pill at the bottom-start.
class _ImageCard extends StatelessWidget {
  const _ImageCard({required this.item, required this.s, required this.onClose});

  final MenuItem item;
  final Strings s;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    // Fills whatever height the sheet gives it (176pt in the design, more
    // on tall phones); the glow and the photo scale with the card.
    return Container(
      decoration: BoxDecoration(color: const Color(0xFFF6F7F4), borderRadius: BorderRadius.circular(24)),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          Center(
            child: FractionallySizedBox(
              heightFactor: 1.25,
              child: AspectRatio(
                aspectRatio: 1,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(colors: [Gr.lime.withValues(alpha: 0.55), Gr.lime.withValues(alpha: 0)]),
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(56, 8, 56, 8),
            child: Center(
              child: item.image == null
                  ? const Icon(Icons.shopping_basket_outlined, size: 64, color: Gr.ink3)
                  : AppImage(
                      url: logoUrlOf(item.image),
                      fit: BoxFit.contain,
                      placeholderColor: Colors.transparent,
                      error: const Icon(Icons.shopping_basket_outlined, size: 64, color: Gr.ink3),
                    ),
            ),
          ),
          // The design (RTL) puts the close button and the discount pill on
          // the left edge, i.e. the END side.
          PositionedDirectional(
            top: 12,
            end: 12,
            child: _SmallCircle(icon: 'close', onTap: onClose, semanticLabel: s.close),
          ),
          if (item.hasDiscount)
            PositionedDirectional(
              bottom: 12,
              end: 12,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(color: Gr.lime, borderRadius: BorderRadius.circular(Gr.pill)),
                child: Text(s.groceryDiscountTag(item.discountPercent!), style: Gr.text(11, weight: 700, color: Gr.onLime)),
              ),
            ),
        ],
      ),
    );
  }
}

/// A 36pt white round button with the design's soft drop shadow.
class _SmallCircle extends StatelessWidget {
  const _SmallCircle({required this.icon, required this.onTap, this.semanticLabel});

  final String icon;
  final VoidCallback onTap;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: semanticLabel,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: Colors.white,
            shape: BoxShape.circle,
            boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.06), offset: const Offset(0, 6), blurRadius: 9)],
          ),
          alignment: Alignment.center,
          child: GrIcon(icon, size: 18, color: Gr.ink),
        ),
      ),
    );
  }
}

class _StockPill extends StatelessWidget {
  const _StockPill({required this.inStock, required this.s});

  final bool inStock;
  final Strings s;

  @override
  Widget build(BuildContext context) {
    final color = inStock ? Gr.primary : Gr.red;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      decoration: BoxDecoration(
        color: (inStock ? Gr.lime : Gr.red).withValues(alpha: inStock ? 0.3 : 0.1),
        borderRadius: BorderRadius.circular(Gr.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Text(inStock ? s.groceryInStock : s.groceryOutOfStock, style: Gr.text(12, weight: 700, color: color)),
        ],
      ),
    );
  }
}

/// A green text link with the small chevron pointing towards the end edge.
class _LinkRow extends StatelessWidget {
  const _LinkRow({required this.label, required this.onTap, this.weight = 600});

  final String label;
  final VoidCallback onTap;
  final int weight;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: Gr.text(12, weight: weight, color: Gr.primary),
          ),
          const SizedBox(width: 2),
          const GrIcon('arrow_small', size: 12, color: Gr.primary, flipForRtl: true),
        ],
      ),
    );
  }
}

/// "منتجات مشابهة": the first products of the same category, as mini cards.
class _Similar extends ConsumerWidget {
  const _Similar({
    required this.token,
    required this.item,
    required this.s,
    required this.onAdd,
    required this.onOpen,
    required this.onSeeAll,
  });

  final String token;
  final MenuItem item;
  final Strings s;
  final ValueChanged<MenuItem> onAdd;
  final ValueChanged<MenuItem> onOpen;
  final VoidCallback onSeeAll;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final page = ref.watch(productPageProvider(ProductQuery(token: token, categoryId: item.categoryId, perPage: 12)));
    final others = (page.value?.items ?? const <MenuItem>[]).where((o) => o.id != item.id).take(10).toList();
    if (page.hasValue && others.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(s.grocerySimilarProducts, style: Gr.text(15, weight: 700)),
            _LinkRow(label: s.seeAll, onTap: onSeeAll),
          ],
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 176,
          child: others.isEmpty
              ? const Center(child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)))
              // A Row (not a ListView): the sheet sizes its image card from the
              // column's intrinsic height, which a viewport cannot report.
              : SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  clipBehavior: Clip.none,
                  child: Row(
                    children: [
                      for (var i = 0; i < others.length; i++) ...[
                        if (i > 0) const SizedBox(width: 10),
                        _MiniCard(item: others[i], onAdd: () => onAdd(others[i]), onOpen: () => onOpen(others[i])),
                      ],
                    ],
                  ),
                ),
        ),
      ],
    );
  }
}

/// `Mini Card`: 112pt wide, 96×80 photo, name, price + 26pt add button.
class _MiniCard extends StatelessWidget {
  const _MiniCard({required this.item, required this.onAdd, required this.onOpen});

  final MenuItem item;
  final VoidCallback onAdd;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onOpen,
      child: Container(
        width: 112,
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: Gr.ink3.withValues(alpha: 0.15)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: SizedBox(
                width: 96,
                height: 80,
                child: item.image == null
                    ? const Icon(Icons.shopping_basket_outlined, size: 32, color: Gr.ink3)
                    : AppImage(url: logoUrlOf(item.image), fit: BoxFit.contain, placeholderColor: Colors.white),
              ),
            ),
            const SizedBox(height: 4),
            SizedBox(
              height: 28,
              child: Text(item.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: Gr.text(11, weight: 700, height: 1.25)),
            ),
            const SizedBox(height: 4),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(item.price.toStringAsFixed(2), style: Gr.text(12, weight: 800, color: Gr.primary)),
                GestureDetector(
                  onTap: item.isOrderable ? onAdd : null,
                  child: Container(
                    width: 26,
                    height: 26,
                    decoration: BoxDecoration(color: item.isOrderable ? Gr.primary : Gr.ink3, shape: BoxShape.circle),
                    alignment: Alignment.center,
                    child: const GrIcon('plus', size: 14, color: Colors.white),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// `Bottom Bar`: quantity stepper on the soft fill + the primary "add to
/// cart" button with the price in lime.
class _BottomBar extends StatelessWidget {
  const _BottomBar({
    required this.quantity,
    required this.total,
    required this.enabled,
    required this.s,
    required this.onChanged,
    required this.onAdd,
  });

  final int quantity;
  final double total;
  final bool enabled;
  final Strings s;
  final ValueChanged<int> onChanged;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    Widget step(IconData icon, VoidCallback? onTap) => GestureDetector(
      onTap: onTap,
      child: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12)),
        child: Icon(icon, size: 18, color: onTap == null ? Gr.ink3 : Gr.ink),
      ),
    );

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.08), offset: const Offset(0, -6), blurRadius: 10)],
      ),
      child: SafeArea(
        top: false,
        minimum: const EdgeInsets.only(bottom: 14),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(Gr.pageX, 14, Gr.pageX, 0),
          // Design order (RTL): the add button on the start edge, the
          // quantity stepper on the end edge.
          child: Row(
            children: [
              Expanded(
                child: Opacity(
                  opacity: enabled ? 1 : 0.5,
                  child: GestureDetector(
                    onTap: enabled ? onAdd : null,
                    child: Container(
                      height: 56,
                      padding: const EdgeInsets.symmetric(horizontal: 18),
                      decoration: BoxDecoration(color: Gr.primary, borderRadius: BorderRadius.circular(18)),
                      child: Row(
                        children: [
                          const Icon(Icons.shopping_bag_outlined, size: 20, color: Colors.white),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              enabled ? s.addToCart : s.soldOut,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Gr.text(15, weight: 700, color: Colors.white),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(Gr.price(total, s.sar), style: Gr.text(15, weight: 800, color: Gr.lime)),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Container(
                height: 56,
                padding: const EdgeInsets.symmetric(horizontal: 6),
                decoration: BoxDecoration(color: const Color(0xFFF6F7F4), borderRadius: BorderRadius.circular(18)),
                child: Row(
                  children: [
                    step(Icons.remove_rounded, quantity > 1 ? () => onChanged(quantity - 1) : null),
                    SizedBox(
                      width: 28,
                      child: Text('$quantity', textAlign: TextAlign.center, style: Gr.text(17, weight: 800)),
                    ),
                    step(Icons.add_rounded, () => onChanged(quantity + 1)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
