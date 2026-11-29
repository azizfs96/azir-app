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
 * "Name agrees" is more than sharing a word: the product's head word must be
 * the thing asked for (بيض بلدي answers بيض; a hair mask "with egg" does not),
 * so category neighbours and long names that merely contain the word stay
 * out. A requested brand is honoured first; with no brand, several brands
 * come back as matches. A requested size is strict: a different size is only
 * ever an alternative. Sold-out matches are returned flagged, and a request
 * whose only matches are sold out is reported as unavailable.
 */
final class ShoppingListMatcher
{
    public const MAX_MATCHES = 6;

    public const MAX_ALTERNATIVES = 4;

    /** Share of the request's words that must be found for a match. */
    private const HIGH = 0.8;

    private const RELEVANT = 0.6;

    /** Below this the product is not even offered as "similar". */
    private const FLOOR = 0.5;

    /** Synonym (keyword) hits are capped so they can never outrank the real name. */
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

        $entries = [];
        $lookup = [];
        foreach ($items as $n => $item) {
            $brandTokens = ArabicText::tokens((string) $item->catalogProduct?->brand);
            $ar = $this->nameTokens($item->name_ar, $brandTokens);
            $en = $this->nameTokens((string) $item->name_en, $brandTokens);
            $all = array_values(array_unique([
                ...ArabicText::tokens($item->name_ar), ...ArabicText::tokens((string) $item->name_en),
                ...$brandTokens, ...ArabicText::tokens((string) $item->unit),
            ]));
            // Inverted index on each word's first and last three letters, so a
            // request only scores the products that could possibly match it.
            foreach ($all as $t) {
                foreach (self::keysOf($t) as $k) {
                    $lookup[$k][$n] = true;
                }
            }
            if ($item->catalogProduct?->barcode) {
                $lookup['#'.$item->catalogProduct->barcode][$n] = true;
            }
            $entries[] = [
                'item' => $item,
                'tokens' => $all,
                'set' => array_fill_keys($all, true),
                // The words that say what the product IS (brand, numbers, units removed).
                'name' => $ar !== [] ? $ar : $en,
                // Arabic names lead with the noun (حليب المراعي), English ones end
                // with it (Almarai Milk). Position 0 is the noun itself; position 1
                // is the next word — "شعيرية أرز" has أرز there and is rice NOODLES.
                'head' => [
                    array_values(array_unique([...array_slice($ar, 0, 1), ...array_slice($en, -1)])),
                    array_values(array_unique([...array_slice($ar, 1, 1), ...array_slice(array_slice($en, 0, -1), -1)])),
                ],
                'brand' => $brandTokens,
                'nameNorm' => ArabicText::normalize($item->name_ar.' '.$item->name_en),
                'size' => self::parseSize((string) $item->unit) ?? self::parseSize($item->name_ar) ?? self::parseSize((string) $item->name_en),
                'barcode' => $item->catalogProduct?->barcode,
                // Can go in the cart right now: merchant switch AND stock.
                'orderable' => $item->isOrderable() && $item->inStock(),
            ];
        }

        return ['entries' => $entries, 'lookup' => $lookup];
    }

    /**
     * Lookup keys for a word: the word itself, and its first and last three
     * letters (a typo or plural ending leaves at least one of them intact).
     *
     * @return string[]
     */
    private static function keysOf(string $token): array
    {
        $keys = [$token];
        if (mb_strlen($token) >= 4) {
            $keys[] = '^'.mb_substr($token, 0, 3);
            $keys[] = '$'.mb_substr($token, -3);
        }

        return $keys;
    }

    /** The entries worth scoring for these request words (plus their synonyms). */
    private function candidates(array $index, array $words, ?string $barcode): array
    {
        $hit = [];
        if ($barcode !== null && isset($index['lookup']['#'.$barcode])) {
            $hit += $index['lookup']['#'.$barcode];
        }
        $expanded = $words;
        foreach ($words as $w) {
            foreach (ArabicText::SYNONYMS[$w] ?? [] as $syn) {
                $expanded[] = ArabicText::normalize($syn);
            }
        }
        foreach (array_unique($expanded) as $w) {
            foreach (self::keysOf($w) as $k) {
                if (isset($index['lookup'][$k])) {
                    $hit += $index['lookup'][$k];
                }
            }
        }
        ksort($hit);

        return array_map(fn ($n) => $index['entries'][$n], array_keys($hit));
    }

    private function matchOne(int $position, RequestedItem $request, array $index): array
    {
        $brandTokens = $request->brand !== null ? ArabicText::tokens($request->brand) : [];
        $nameTokens = $this->nameTokens($request->name, $brandTokens);
        $keywordPhrases = array_values(array_filter(array_map(fn ($k) => $this->nameTokens($k, $brandTokens), $request->keywords)));
        $attributeTokens = $this->nameTokens(implode(' ', $request->attributes), $brandTokens);
        $requestedSize = $request->size !== null ? (self::parseSize($request->size) ?? self::descriptiveSize($request->size)) : null;
        $nameNorm = implode(' ', $nameTokens);

        $matches = [];
        $alternatives = [];
        $words = array_values(array_unique([...$nameTokens, ...array_merge([], ...$keywordPhrases), ...$brandTokens]));

        foreach ($this->candidates($index, $words, $request->name) as $entry) {
            // An exact barcode typed into the list is as good as it gets.
            if ($entry['barcode'] !== null && $request->name === $entry['barcode']) {
                $matches[] = ['entry' => $entry, 'score' => 1.0, 'confidence' => 'high'];

                continue;
            }

            $stats = $nameTokens === [] ? ['recall' => 0.0, 'coverage' => 0.0, 'head' => false, 'headPos' => null] : $this->stats($nameTokens, $entry);
            foreach ($keywordPhrases as $phrase) {
                $k = $this->stats($phrase, $entry);
                $k['recall'] = min(self::KEYWORD_CAP, $k['recall']);
                if ($k['recall'] > $stats['recall'] || ($k['recall'] === $stats['recall'] && $k['head'] && ! $stats['head'])) {
                    $stats = $k;
                }
            }
            $recall = $stats['recall'];
            if ($recall < self::FLOOR) {
                continue;
            }
            // The word appears somewhere inside a long name about something else.
            if (! $stats['head'] && $stats['coverage'] < 0.25) {
                continue;
            }
            if ($nameNorm !== '' && mb_strlen($nameNorm) >= 4 && str_contains($entry['nameNorm'], $nameNorm)) {
                $recall = min(1.0, $recall + 0.1);
            }

            $brandOk = $brandTokens !== [] ? $this->allMatch($brandTokens, $entry) : null;
            $sizeOk = $requestedSize !== null ? $this->compareSize($requestedSize, $entry) : null;
            $attr = $attributeTokens !== [] && $this->anyMatch($attributeTokens, $entry) ? 0.05 : 0.0;

            // "أرز" leads "أرز بسمتي" (the product IS rice) well ahead of "شعيرية أرز" (made of rice).
            $headBonus = match ($stats['headPos']) { 0 => 0.12, 1 => 0.04, default => 0.0 };
            $score = round(
                $recall * 0.5 + $stats['coverage'] * 0.15 + $headBonus
                + ($brandOk === true ? 0.15 : 0) + ($sizeOk === true ? 0.1 : 0) + $attr,
                3,
            );

            if ($recall < self::RELEVANT) {
                // Only part of the name agrees (حليب طازج ↔ حليب نادك): offer, do not match.
                $alternatives[] = ['entry' => $entry, 'score' => $score, 'reason' => 'similar'];

                continue;
            }
            if ($brandOk === false || $sizeOk === false) {
                $alternatives[] = ['entry' => $entry, 'score' => $score, 'reason' => $brandOk === false ? 'brand' : 'size'];

                continue;
            }

            $anchored = $stats['head'] || $stats['coverage'] >= 0.5;
            $high = $recall >= self::HIGH
                && $anchored
                && ($brandOk === null || $brandOk === true)
                && ($requestedSize === null || $sizeOk === true);
            $matches[] = ['entry' => $entry, 'score' => $score, 'confidence' => $high ? 'high' : 'medium'];
        }

        usort($matches, fn ($a, $b) => [$b['confidence'] === 'high', $b['entry']['orderable'], $b['score'], -$b['entry']['item']->price]
            <=> [$a['confidence'] === 'high', $a['entry']['orderable'], $a['score'], -$a['entry']['item']->price]);
        usort($alternatives, fn ($a, $b) => [$b['entry']['orderable'], $b['reason'] !== 'similar', $b['score']]
            <=> [$a['entry']['orderable'], $a['reason'] !== 'similar', $a['score']]);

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

    /** Product-name tokens: no numbers, no unit words, no brand words, no size adjectives. */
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

    /**
     * How well a phrase describes the product:
     *  recall   — share of the phrase's words found in the product,
     *  coverage — share of the product's own name words the phrase accounts for,
     *  head     — the phrase names the product's head word (what it IS).
     *
     * @return array{recall: float, coverage: float, head: bool}
     */
    private function stats(array $tokens, array $entry): array
    {
        $hits = 0;
        $headPos = null; // 0 = the product's own noun, 1 = the word after it
        foreach ($tokens as $t) {
            if ($this->tokenMatches($t, $entry)) {
                $hits++;
            }
            foreach ($entry['head'] as $pos => $words) {
                if ($headPos !== null && $headPos <= $pos) {
                    continue;
                }
                foreach ($words as $h) {
                    if ($this->same($t, $h)) {
                        $headPos = $pos;
                        break;
                    }
                }
            }
        }
        $head = $headPos !== null;
        $covered = 0;
        foreach ($entry['name'] as $n) {
            foreach ($tokens as $t) {
                if ($this->same($t, $n)) {
                    $covered++;
                    break;
                }
            }
        }

        return [
            'recall' => $hits / count($tokens),
            'coverage' => $entry['name'] === [] ? 0.0 : $covered / count($entry['name']),
            'head' => $head,
            'headPos' => $headPos,
        ];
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
        foreach (ArabicText::SYNONYMS[$token] ?? [] as $syn) {
            if (isset($entry['set'][ArabicText::normalize($syn)])) {
                return true;
            }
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

    /** Two single tokens name the same word (exact, synonym, or fuzzy). */
    private function same(string $a, string $b): bool
    {
        if ($a === $b || ArabicText::similar($a, $b)) {
            return true;
        }
        foreach (ArabicText::SYNONYMS[$a] ?? [] as $syn) {
            if (ArabicText::normalize($syn) === $b) {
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
