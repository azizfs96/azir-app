<?php

namespace App\Domain\SmartList;

use App\Http\Resources\MenuItemResource;
use App\Models\MenuItem;
use App\Models\Store;

/**
 * Finds, for each requested item, the store's own products that answer it.
 *
 * Everything is scored against menu_items (the rows the storefront already
 * sells), so prices, stock and availability are the live ones. Priority:
 *
 *   1. name + brand + size all agree            → match, high confidence
 *   2. name + brand, or name + size, or name     → match, medium confidence
 *   3. name agrees but brand or size differs     → alternative (never silently
 *      substituted; shown separately with the reason)
 *   4. nothing resembles the product             → unmatched
 *
 * A requested brand is honoured first; with no brand, several brands come
 * back as matches. A requested size is strict: a different size is only ever
 * an alternative. Sold-out matches are returned flagged, and a request whose
 * only matches are sold out is reported as unavailable.
 */
final class ShoppingListMatcher
{
    public const MAX_MATCHES = 4;

    public const MAX_ALTERNATIVES = 4;

    private const HIGH = 0.8;

    private const RELEVANT = 0.6;

    /** Keyword (synonym) hits are capped so they can never outrank the real name. */
    private const KEYWORD_CAP = 0.7;

    private const LARGE = ['كبير', 'كبيره', 'عائلي', 'عائليه', 'جامبو', 'large', 'big', 'family', 'jumbo', 'xl'];

    private const SMALL = ['صغير', 'صغيره', 'ميني', 'small', 'mini'];

    /**
     * @param  RequestedItem[]  $requests
     * @return array<int, array<string, mixed>>
     */
    public function match(Store $store, array $requests): array
    {
        $index = $this->index($store);
        $out = [];
        foreach (array_values($requests) as $i => $request) {
            $out[] = $this->matchOne($i, $request, $index);
        }

        return $out;
    }

    /** One pass over the store's products, tokenised once for all requests. */
    private function index(Store $store): array
    {
        $items = MenuItem::query()
            ->where('store_id', $store->id)
            ->where('is_active', true)
            ->with('catalogProduct:id,brand,barcode')
            ->orderBy('sort_order')->orderBy('id')
            ->get();

        $index = [];
        foreach ($items as $item) {
            $brand = $item->catalogProduct?->brand;
            $ar = ArabicText::tokens($item->name_ar);
            $en = ArabicText::tokens((string) $item->name_en);
            $brandTokens = ArabicText::tokens((string) $brand);
            $all = array_values(array_unique([...$ar, ...$en, ...$brandTokens, ...ArabicText::tokens((string) $item->unit)]));
            $index[] = [
                'item' => $item,
                'tokens' => $all,
                'set' => array_fill_keys($all, true),
                'brand' => $brandTokens,
                'nameNorm' => ArabicText::normalize($item->name_ar.' '.$item->name_en),
                'size' => self::parseSize((string) $item->unit) ?? self::parseSize($item->name_ar) ?? self::parseSize((string) $item->name_en),
                'barcode' => $item->catalogProduct?->barcode,
                // Can go in the cart right now: merchant switch AND stock.
                'orderable' => $item->isOrderable() && $item->inStock(),
            ];
        }

        return $index;
    }

    private function matchOne(int $position, RequestedItem $request, array $index): array
    {
        $brandTokens = $request->brand !== null ? ArabicText::tokens($request->brand) : [];
        $nameTokens = $this->nameTokens($request->name, $brandTokens);
        $keywordPhrases = array_map(fn ($k) => $this->nameTokens($k, $brandTokens), $request->keywords);
        $attributeTokens = $this->nameTokens(implode(' ', $request->attributes), $brandTokens);
        $requestedSize = $request->size !== null ? (self::parseSize($request->size) ?? self::descriptiveSize($request->size)) : null;
        $nameNorm = implode(' ', $nameTokens);

        $matches = [];
        $alternatives = [];

        foreach ($index as $entry) {
            // An exact barcode typed into the list is as good as it gets.
            if ($entry['barcode'] !== null && $request->name === $entry['barcode']) {
                $matches[] = ['entry' => $entry, 'score' => 1.0, 'confidence' => 'high'];

                continue;
            }

            $name = $nameTokens === [] ? 0.0 : $this->phraseScore($nameTokens, $entry);
            foreach ($keywordPhrases as $phrase) {
                if ($phrase !== []) {
                    $name = max($name, min(self::KEYWORD_CAP, $this->phraseScore($phrase, $entry)));
                }
            }
            if ($name < self::RELEVANT) {
                continue;
            }
            if ($nameNorm !== '' && mb_strlen($nameNorm) >= 4 && str_contains($entry['nameNorm'], $nameNorm)) {
                $name = min(1.0, $name + 0.1);
            }

            $brandOk = null; // null = no brand requested
            if ($brandTokens !== []) {
                $brandOk = $this->allMatch($brandTokens, $entry);
            }

            $sizeOk = null; // null = no size requested or cannot be compared
            if ($requestedSize !== null) {
                $sizeOk = $this->compareSize($requestedSize, $entry);
            }

            $attr = $attributeTokens !== [] && $this->anyMatch($attributeTokens, $entry) ? 0.05 : 0.0;
            $score = round($name * 0.65 + ($brandOk === true ? 0.2 : 0) + ($sizeOk === true ? 0.15 : 0) + $attr, 3);

            if ($brandOk === false || $sizeOk === false) {
                $alternatives[] = ['entry' => $entry, 'score' => $score, 'reason' => $brandOk === false ? 'brand' : 'size'];

                continue;
            }

            $high = $name >= self::HIGH
                && ($brandOk === null || $brandOk === true)
                && ($requestedSize === null || $sizeOk === true);
            $matches[] = ['entry' => $entry, 'score' => $score, 'confidence' => $high ? 'high' : 'medium'];
        }

        usort($matches, fn ($a, $b) => [$b['confidence'] === 'high', $b['score'], $b['entry']['orderable'], -$b['entry']['item']->price]
            <=> [$a['confidence'] === 'high', $a['score'], $a['entry']['orderable'], -$a['entry']['item']->price]);
        usort($alternatives, fn ($a, $b) => [$b['entry']['orderable'], $b['score']] <=> [$a['entry']['orderable'], $a['score']]);

        $matches = array_slice($matches, 0, self::MAX_MATCHES);
        $alternatives = array_slice($alternatives, 0, self::MAX_ALTERNATIVES);

        $orderableMatch = array_filter($matches, fn ($m) => $m['entry']['orderable']);
        $status = match (true) {
            $orderableMatch !== [] => 'matched',
            $matches !== [] => 'unavailable',
            $alternatives !== [] => 'alternative',
            default => 'unmatched',
        };
        $suggested = null;
        foreach ($matches as $m) {
            if ($m['confidence'] === 'high' && $m['entry']['orderable']) {
                $suggested = $m['entry']['item']->id;
                break;
            }
        }

        return [
            'index' => $position,
            'request' => $request->toArray(),
            'status' => $status,
            'suggested_item_id' => $suggested,
            'matches' => array_map(fn ($m) => [
                'confidence' => $m['confidence'],
                'score' => $m['score'],
                'item' => $this->resource($m['entry']['item']),
            ], $matches),
            'alternatives' => array_map(fn ($a) => [
                'reason' => $a['reason'],
                'score' => $a['score'],
                'item' => $this->resource($a['entry']['item']),
            ], $alternatives),
        ];
    }

    private function resource(MenuItem $item): array
    {
        return (new MenuItemResource($item))->resolve();
    }

    /** Product-name tokens: no numbers, no unit words, no brand words. */
    private function nameTokens(string $text, array $brandTokens): array
    {
        return array_values(array_filter(
            ArabicText::tokens($text),
            fn ($t) => ! ArabicText::isNumber($t)
                && ! in_array($t, ArabicText::UNIT_WORDS, true)
                && ! in_array($t, $brandTokens, true)
                && ! in_array($t, self::LARGE, true)
                && ! in_array($t, self::SMALL, true),
        ));
    }

    /** Share of the phrase's tokens found in the product (exact or fuzzy). */
    private function phraseScore(array $tokens, array $entry): float
    {
        $hits = 0;
        foreach ($tokens as $t) {
            if ($this->tokenMatches($t, $entry)) {
                $hits++;
            }
        }

        return $hits / count($tokens);
    }

    private function allMatch(array $tokens, array $entry): bool
    {
        foreach ($tokens as $t) {
            if (! $this->tokenMatches($t, $entry)) {
                return false;
            }
        }

        return $tokens !== [];
    }

    private function anyMatch(array $tokens, array $entry): bool
    {
        foreach ($tokens as $t) {
            if ($this->tokenMatches($t, $entry)) {
                return true;
            }
        }

        return false;
    }

    private function tokenMatches(string $token, array $entry): bool
    {
        if (isset($entry['set'][$token])) {
            return true;
        }
        if (mb_strlen($token) < 3) {
            return false;
        }
        foreach ($entry['tokens'] as $candidate) {
            if (ArabicText::similar($token, $candidate)) {
                return true;
            }
        }

        return false;
    }

    /** @return array{kind: string, value: float}|null */
    public static function parseSize(string $text): ?array
    {
        $norm = ArabicText::normalize($text);
        if ($norm === '' || ! preg_match_all(
            '/(\d+(?:\.\d+)?)\s*(كجم|كيلو|كغم|كغ|kg|kilo|kilos|جم|جرام|غرام|غم|غ|g|gm|gr|gram|grams|لتر|ليتر|l|ltr|liter|litre|liters|litres|مل|ملل|ملي|ml|حبه|حبات|pcs|pc|pieces|piece|كيس|اكياس|bags|قطعه|قطع|tablets|tabs)(?!\p{L})/u',
            $norm,
            $m,
            PREG_SET_ORDER,
        )) {
            return null;
        }
        // "40 × 330 مل": the last measurement is the unit size.
        $last = end($m);
        $value = (float) $last[1];
        $unit = $last[2];

        return match (true) {
            in_array($unit, ['كجم', 'كيلو', 'كغم', 'كغ', 'kg', 'kilo', 'kilos'], true) => ['kind' => 'mass', 'value' => $value * 1000],
            in_array($unit, ['جم', 'جرام', 'غرام', 'غم', 'غ', 'g', 'gm', 'gr', 'gram', 'grams'], true) => ['kind' => 'mass', 'value' => $value],
            in_array($unit, ['لتر', 'ليتر', 'l', 'ltr', 'liter', 'litre', 'liters', 'litres'], true) => ['kind' => 'volume', 'value' => $value * 1000],
            in_array($unit, ['مل', 'ملل', 'ملي', 'ml'], true) => ['kind' => 'volume', 'value' => $value],
            default => ['kind' => 'count', 'value' => $value],
        };
    }

    /** @return array{kind: string, value: float}|null */
    private static function descriptiveSize(string $text): ?array
    {
        foreach (ArabicText::tokens($text) as $t) {
            if (in_array($t, self::LARGE, true)) {
                return ['kind' => 'large', 'value' => 0];
            }
            if (in_array($t, self::SMALL, true)) {
                return ['kind' => 'small', 'value' => 0];
            }
        }

        return null;
    }

    /** true = same size, false = a different size, null = cannot tell. */
    private function compareSize(array $requested, array $entry): ?bool
    {
        if ($requested['kind'] === 'large' || $requested['kind'] === 'small') {
            $words = $requested['kind'] === 'large' ? self::LARGE : self::SMALL;
            foreach ($words as $w) {
                if (isset($entry['set'][$w])) {
                    return true;
                }
            }

            return null;
        }
        $size = $entry['size'];
        if ($size === null) {
            return null;
        }
        if ($size['kind'] !== $requested['kind']) {
            // Milk asked for in litres but sold by the gram is a different size.
            return false;
        }
        $max = max($size['value'], $requested['value']);

        return $max > 0 && abs($size['value'] - $requested['value']) / $max <= 0.12;
    }
}
