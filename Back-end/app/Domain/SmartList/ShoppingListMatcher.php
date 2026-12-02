<?php

namespace App\Domain\SmartList;

use App\Http\Resources\MenuItemResource;
use App\Models\MenuItem;
use App\Models\Store;

/**
 * Finds, for each requested item, the store's own products that answer it.
 *
 * Everything is scored against menu_items (the rows the storefront already
 * sells), so prices, stock and availability are the live ones. Candidates
 * come from `menu_items.search_text` (the normalised words of each product,
 * kept by the model), so a 20k-product supermarket never has to be loaded
 * into memory. Priority:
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
 * out. Pet food never answers a human grocery. A requested brand is honoured
 * first; with no brand, several brands come back as matches. A requested
 * size is strict: a different size is only ever an alternative; "الكبير" /
 * "الصغير" pick the largest / smallest pack. Sold-out matches are returned
 * flagged, and a request whose only matches are sold out is reported as
 * unavailable.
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

    /** Products for animals: never an answer to a human shopping line unless asked for. */
    private const PET = '/قطط|للقط|قطه|كلاب|للكلب|حيوانات|اليفه|طيور|هامستر|\bcats?\b|\bkittens?\b|\bdogs?\b|\bpupp|\bpets?\b|\bbirds?\b/u';

    /**
     * Where a product name stops describing the product and starts describing
     * extras. Arabic puts flavours after the noun (حليب بنكهة الموز); English
     * puts them before it (Banana Flavoured Milk), so only clauses are cut there.
     */
    private const CUT_AR = '/\s(?:في|مع|بنكهه|بطعم|برائحه|داخل|من|لل\p{L}+)\s/u';

    private const CUT_EN = '/\s(?:in|with|of|for|and)\s/u';

    /**
     * At most this many products are scored for one requested item. The
     * candidates come from the store in menu order, so a generic word in a
     * huge catalogue still answers from its first few hundred hits.
     */
    public const MAX_CANDIDATES = 600;

    /**
     * @param  RequestedItem[]  $requests
     * @return array<int, array<string, mixed>>
     */
    public function match(Store $store, array $requests): array
    {
        $out = [];
        foreach (array_values($requests) as $i => $request) {
            $out[] = $this->matchOne($i, $request, $store);
        }

        return $out;
    }

    /**
     * The words a product can be found by — its name (both scripts), brand,
     * unit and barcode, normalised and space-delimited so a LIKE on
     * `menu_items.search_text` is the inverted index. Stored on the row by
     * the model (see MenuItem::buildSearchText) and rebuilt by `menu:search-index`.
     */
    public static function searchText(string $nameAr, ?string $nameEn, ?string $brand, ?string $unit, ?string $barcode): string
    {
        $all = array_values(array_unique([
            ...ArabicText::tokens($nameAr), ...ArabicText::tokens((string) $nameEn),
            ...ArabicText::tokens((string) $brand), ...ArabicText::tokens((string) $unit),
        ]));
        if ($barcode !== null && $barcode !== '') {
            $all[] = '#'.$barcode;
        }

        return $all === [] ? '' : ' '.implode(' ', $all).' ';
    }

    /** Everything the scorer needs to know about one product, tokenised once. */
    private function entry(MenuItem $item): array
    {
        $brandTokens = ArabicText::tokens((string) $item->catalogProduct?->brand);
        $ar = $this->nameTokens($item->name_ar, $brandTokens);
        $en = $this->nameTokens((string) $item->name_en, $brandTokens);
        $arHead = $this->nameTokens($this->cut($item->name_ar, self::CUT_AR), $brandTokens);
        $enHead = $this->nameTokens($this->cut((string) $item->name_en, self::CUT_EN), $brandTokens);
        $all = array_values(array_unique([
            ...ArabicText::tokens($item->name_ar), ...ArabicText::tokens((string) $item->name_en),
            ...$brandTokens, ...ArabicText::tokens((string) $item->unit),
        ]));
        $nameNorm = ArabicText::normalize($item->name_ar.' '.$item->name_en);

        return [
            'item' => $item,
            'tokens' => $all,
            'set' => array_fill_keys($all, true),
            // The words that say what the product IS (numbers and units removed),
            // per script — an Arabic request is judged against the Arabic name,
            // an English one against the English name. The brand counts: a
            // shopper asking for "اندومي" or "نسكافيه" names the product by its brand.
            'nameAr' => array_values(array_unique([...$brandTokens, ...$ar])),
            'nameEn' => array_values(array_unique([...$brandTokens, ...$en])),
            // Arabic names lead with the noun (حليب المراعي), English ones end
            // with it (Almarai Milk), both before any "with/في" clause. Position
            // 0 is the noun itself (or the brand); position 1 the word after it —
            // "شعيرية أرز" has أرز there and is rice NOODLES.
            'headAr' => $ar === [] ? [] : [
                array_values(array_unique([...$brandTokens, ...array_slice($arHead, 0, 1)])),
                array_slice($arHead, 1, 1),
            ],
            'headEn' => $en === [] ? [] : [
                array_values(array_unique([...$brandTokens, ...array_slice($enHead, -1)])),
                array_slice(array_slice($enHead, 0, -1), -1),
            ],
            'brand' => $brandTokens,
            'nameNorm' => $nameNorm,
            'size' => self::parseSize((string) $item->unit) ?? self::parseSize($item->name_ar) ?? self::parseSize((string) $item->name_en),
            'variant' => self::parseVariant($nameNorm),
            'pet' => (bool) preg_match(self::PET, $nameNorm),
            'barcode' => $item->catalogProduct?->barcode,
            // Can go in the cart right now: merchant switch AND stock.
            'orderable' => $item->isOrderable() && $item->inStock(),
        ];
    }

    /** The part of a name before "with / في / بنكهة …". */
    private function cut(string $name, string $pattern): string
    {
        $norm = ArabicText::normalize($name);
        $parts = preg_split($pattern, ' '.$norm.' ', 2) ?: [$norm];

        return trim($parts[0]);
    }

    /**
     * LIKE patterns for a word against `search_text`: the word itself, and
     * its first and last three letters (a typo or plural ending leaves at
     * least one of them intact).
     *
     * @return string[]
     */
    private static function patternsOf(string $token): array
    {
        $t = addcslashes($token, '%_\\');
        $patterns = ['% '.$t.' %'];
        if (mb_strlen($token) >= 4) {
            $patterns[] = '% '.addcslashes(mb_substr($token, 0, 3), '%_\\').'%';
            $patterns[] = '%'.addcslashes(mb_substr($token, -3), '%_\\').' %';
        }

        return $patterns;
    }

    /**
     * The products worth scoring for these request words (plus their
     * synonyms): one query over the store's search text, in menu order.
     */
    private function candidates(Store $store, array $words, ?string $barcode): array
    {
        $patterns = [];
        if ($barcode !== null && $barcode !== '') {
            $patterns[] = '% #'.addcslashes($barcode, '%_\\').' %';
        }
        $expanded = $words;
        foreach ($words as $w) {
            foreach (ArabicText::SYNONYMS[$w] ?? [] as $syn) {
                $expanded[] = ArabicText::normalize($syn);
            }
            // A doubled letter typo (حلييب) still finds the real word's keys.
            $expanded[] = preg_replace('/(\p{L})\1+/u', '$1', $w) ?? $w;
        }
        foreach (array_unique(array_filter($expanded, fn ($w) => $w !== '')) as $w) {
            array_push($patterns, ...self::patternsOf($w));
        }
        if ($patterns === []) {
            return [];
        }
        $patterns = array_values(array_unique($patterns));

        $items = MenuItem::query()
            ->where('store_id', $store->id)
            ->where('is_active', true)
            ->where(function ($q) use ($patterns) {
                foreach ($patterns as $p) {
                    $q->orWhere('search_text', 'like', $p);
                }
            })
            ->with('catalogProduct:id,brand,barcode')
            ->orderBy('sort_order')->orderBy('id')
            ->limit(self::MAX_CANDIDATES)
            ->get();

        return array_map(fn (MenuItem $item) => $this->entry($item), $items->all());
    }

    private function matchOne(int $position, RequestedItem $request, Store $store): array
    {
        $brandTokens = $request->brand !== null ? ArabicText::tokens($request->brand) : [];
        $nameTokens = $this->nameTokens($request->name, $brandTokens);
        $keywordPhrases = array_values(array_filter(array_map(fn ($k) => $this->nameTokens($k, $brandTokens), $request->keywords)));
        $attributeTokens = $this->nameTokens(implode(' ', $request->attributes), $brandTokens);
        $requestedSize = $request->size !== null ? (self::parseSize($request->size) ?? self::descriptiveSize($request->size)) : null;
        $variant = self::parseVariant(ArabicText::normalize($request->text.' '.implode(' ', $request->attributes).' '.$request->size));
        $nameNorm = implode(' ', $nameTokens);
        $wantsPet = (bool) preg_match(self::PET, ArabicText::normalize($request->text.' '.$request->name.' '.implode(' ', $request->keywords)));
        $words = array_values(array_unique([...$nameTokens, ...array_merge([], ...$keywordPhrases), ...$brandTokens]));

        $scored = [];
        foreach ($this->candidates($store, $words, $request->name) as $entry) {
            if ($entry['pet'] && ! $wantsPet) {
                continue;
            }
            // An exact barcode typed into the list is as good as it gets.
            if ($entry['barcode'] !== null && $request->name === $entry['barcode']) {
                $scored[] = ['entry' => $entry, 'recall' => 1.0, 'stats' => ['coverage' => 1.0, 'head' => true, 'headPos' => 0, 'exact' => 1.0], 'brandOk' => true, 'sizeOk' => true, 'attr' => 0.0];

                continue;
            }

            $stats = $nameTokens === [] ? ['recall' => 0.0, 'coverage' => 0.0, 'head' => false, 'headPos' => null, 'exact' => 0.0] : $this->stats($nameTokens, $entry);
            // Synonyms (موية→مياه, tuna→تونة) only step in when the words as
            // written did not describe the product on their own; they never
            // override a name that already matched.
            if ($stats['recall'] < self::RELEVANT) {
                foreach ($keywordPhrases as $phrase) {
                    $k = $this->stats($phrase, $entry);
                    // A one-word synonym stands for one word of the request, not all of it:
                    // "tuna" alone cannot answer "أكل قطط تونة".
                    $share = $nameTokens === [] ? 1.0 : min(1.0, count($phrase) / count($nameTokens));
                    $k['recall'] = min(self::KEYWORD_CAP, $k['recall'] * $share);
                    if ($k['recall'] > $stats['recall'] || ($k['recall'] === $stats['recall'] && $k['head'] && ! $stats['head'])) {
                        $stats = $k;
                    }
                }
            }
            $recall = $stats['recall'];
            if ($recall < self::FLOOR) {
                continue;
            }
            // The word appears somewhere inside a long name about something else.
            if (! $stats['head'] && $stats['coverage'] < 0.34) {
                continue;
            }
            if ($nameNorm !== '' && mb_strlen($nameNorm) >= 4 && str_contains($entry['nameNorm'], $nameNorm)) {
                $recall = min(1.0, $recall + 0.1);
            }

            $brandOk = $brandTokens !== [] ? $this->allMatch($brandTokens, $entry) : null;
            $sizeOk = $requestedSize !== null ? $this->compareSize($requestedSize, $entry) : null;
            if ($variant !== null) {
                // "مقاس 4": the product must carry that number as its variant.
                $sizeOk = $entry['variant'] === null ? ($sizeOk ?? null) : ($entry['variant'] === $variant);
            }
            $attr = $attributeTokens !== [] && $this->anyMatch($attributeTokens, $entry) ? 0.05 : 0.0;

            $scored[] = compact('entry', 'recall', 'stats', 'brandOk', 'sizeOk', 'attr');
        }

        // "الكبير" / "الصغير": the biggest / smallest pack among the real matches
        // is the size asked for; the others are size alternatives.
        if ($requestedSize !== null && in_array($requestedSize['kind'], ['large', 'small'], true)) {
            $this->resolveDescriptiveSize($scored, $requestedSize['kind']);
        }

        $matches = [];
        $alternatives = [];
        foreach ($scored as $row) {
            ['entry' => $entry, 'recall' => $recall, 'stats' => $stats, 'brandOk' => $brandOk, 'sizeOk' => $sizeOk, 'attr' => $attr] = $row;

            // "أرز" leads "أرز بسمتي" (the product IS rice) well ahead of "شعيرية أرز" (made of rice).
            $headBonus = match ($stats['headPos'] ?? null) {
                0 => 0.12, 1 => 0.04, default => 0.0
            };
            $score = round(
                $recall * 0.5 + $stats['coverage'] * 0.15 + $headBonus + ($stats['exact'] ?? 0) * 0.05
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
                && (($requestedSize === null && $variant === null) || $sizeOk === true);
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

    /**
     * Among the rows that would be matches, mark the biggest (or smallest) pack
     * of each measurement kind as the requested size and the rest as a
     * different size. Rows without a parseable size are left undecided.
     */
    private function resolveDescriptiveSize(array &$scored, string $kind): void
    {
        $extreme = [];
        foreach ($scored as $row) {
            if ($row['recall'] < self::RELEVANT || $row['brandOk'] === false || $row['entry']['size'] === null) {
                continue;
            }
            $size = $row['entry']['size'];
            $current = $extreme[$size['kind']] ?? null;
            if ($current === null || ($kind === 'large' ? $size['value'] > $current : $size['value'] < $current)) {
                $extreme[$size['kind']] = $size['value'];
            }
        }
        foreach ($scored as &$row) {
            $size = $row['entry']['size'];
            if ($size === null || ! isset($extreme[$size['kind']])) {
                continue;
            }
            if ($row['sizeOk'] !== true) {
                $row['sizeOk'] = abs($size['value'] - $extreme[$size['kind']]) < 1e-6;
            }
        }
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
     *  exact    — share found as the very same word (not fuzzily),
     *  coverage — share of the product's own name words the phrase accounts for,
     *  head     — the phrase names the product's head word (what it IS), and where.
     *
     * @return array{recall: float, exact: float, coverage: float, head: bool, headPos: int|null}
     */
    private function stats(array $tokens, array $entry): array
    {
        // Judge an Arabic phrase by the Arabic name and an English one by the
        // English name; fall back to the other script when a product lacks one.
        $arabic = (bool) preg_match('/\p{Arabic}/u', implode('', $tokens));
        $heads = $arabic ? ($entry['headAr'] ?: $entry['headEn']) : ($entry['headEn'] ?: $entry['headAr']);
        $name = $arabic ? ($entry['nameAr'] ?: $entry['nameEn']) : ($entry['nameEn'] ?: $entry['nameAr']);

        $hits = 0;
        $exact = 0;
        $headPos = null; // 0 = the product's own noun (or brand), 1 = the word after it
        foreach ($tokens as $t) {
            $m = $this->tokenMatches($t, $entry);
            if ($m > 0) {
                $hits++;
            }
            if ($m === 2) {
                $exact++;
            }
            foreach ($heads as $pos => $words) {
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
        $covered = 0;
        foreach ($name as $n) {
            foreach ($tokens as $t) {
                if ($this->same($t, $n)) {
                    $covered++;
                    break;
                }
            }
        }

        return [
            'recall' => $hits / count($tokens),
            'exact' => $exact / count($tokens),
            'coverage' => $name === [] ? 0.0 : $covered / count($name),
            'head' => $headPos !== null,
            'headPos' => $headPos,
        ];
    }

    private function allMatch(array $tokens, array $entry): bool
    {
        foreach ($tokens as $t) {
            if ($this->tokenMatches($t, $entry) === 0) {
                return false;
            }
        }

        return $tokens !== [];
    }

    private function anyMatch(array $tokens, array $entry): bool
    {
        foreach ($tokens as $t) {
            if ($this->tokenMatches($t, $entry) > 0) {
                return true;
            }
        }

        return false;
    }

    /** 2 = the same word (or a synonym), 1 = a fuzzy match, 0 = not in the product. */
    private function tokenMatches(string $token, array $entry): int
    {
        if (isset($entry['set'][$token])) {
            return 2;
        }
        foreach (ArabicText::SYNONYMS[$token] ?? [] as $syn) {
            if (isset($entry['set'][ArabicText::normalize($syn)])) {
                return 2;
            }
        }
        if (mb_strlen($token) < 3) {
            return 0;
        }
        foreach ($entry['tokens'] as $candidate) {
            if (ArabicText::similar($token, $candidate)) {
                return 1;
            }
        }

        return 0;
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
            '/(\d+(?:\.\d+)?)\s*(كجم|كيلو|كغم|كغ|kg|kilo|kilos|جم|جرام|غرام|غم|غ|g|gm|gr|gram|grams|لتر|ليتر|l|ltr|liter|litre|liters|litres|مل|ملل|ملي|ml|حبه|حبات|pcs|pc|pieces|piece|كيس|اكياس|bags|قطعه|قطع|tablets|tabs|منديل|مناديل|sheets|sheet|حفاض|حفاضه|حفاضات|diapers|wipes|قرص|اقراص|كبسوله|كبسولات|capsules|rolls|لفه|لفات)(?!\p{L})/u',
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

    /** "مقاس 4" / "size 5" / "رقم 3" → "4"; null when the text has no such variant. */
    public static function parseVariant(string $normalizedText): ?string
    {
        if (preg_match('/(?:^|\s)(?:مقاس|قياس|رقم|size|no)\s*(\d{1,2})(?!\d)/u', $normalizedText, $m)) {
            return $m[1];
        }

        return null;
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

            return null; // resolved later against the other matches' pack sizes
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
