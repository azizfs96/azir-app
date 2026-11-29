<?php

namespace App\Domain\SmartList;

/**
 * A dictionary-free fallback for when the language model is not configured
 * or not answering: split the list on separators and conjunctions, pull the
 * quantity, pack unit and size out of each piece, and leave the rest as the
 * product name. Cruder than the model (it does not know brands or flavours)
 * but it keeps the feature working.
 */
final class HeuristicListParser
{
    private const NUMBER_WORDS = [
        'واحد' => 1, 'واحده' => 1, 'اثنين' => 2, 'اثنان' => 2, 'ثنتين' => 2, 'ثلاث' => 3, 'ثلاثه' => 3, 'اربع' => 4, 'اربعه' => 4, 'خمس' => 5, 'خمسه' => 5,
        'ست' => 6, 'سته' => 6, 'سبع' => 7, 'سبعه' => 7, 'ثمان' => 8, 'ثمانيه' => 8, 'تسع' => 9, 'تسعه' => 9, 'عشر' => 10, 'عشره' => 10,
        'one' => 1, 'two' => 2, 'three' => 3, 'four' => 4, 'five' => 5, 'six' => 6, 'seven' => 7, 'eight' => 8, 'nine' => 9, 'ten' => 10,
    ];

    /** "دزينة بيض" is one 12-pack, not twelve of something. */
    private const DOZEN = ['دزينه', 'درزن', 'dozen'];

    /** "مقاس 4", "size 5" — a variant, not a pack size or a quantity. */
    private const VARIANT_WORDS = ['مقاس', 'قياس', 'رقم', 'size', 'no'];

    /** Dual forms: "كرتونين" = 2 cartons. token → [count, unit]. */
    private const DUALS = [
        'كرتونين' => [2, 'carton'], 'علبتين' => [2, 'can'], 'حبتين' => [2, 'piece'], 'كيسين' => [2, 'bag'], 'قطعتين' => [2, 'piece'],
        'كيلوين' => [2, 'kg'], 'لترين' => [2, 'l'], 'باكيتين' => [2, 'pack'], 'عبوتين' => [2, 'pack'], 'دزينتين' => [24, 'piece'],
    ];

    private const PACK_UNITS = [
        'كرتون' => 'carton', 'كراتين' => 'carton', 'علبه' => 'can', 'علب' => 'can', 'حبه' => 'piece', 'حبات' => 'piece', 'كيس' => 'bag', 'اكياس' => 'bag',
        'قطعه' => 'piece', 'قطع' => 'piece', 'باكيت' => 'pack', 'باكت' => 'pack', 'عبوه' => 'pack', 'عبوات' => 'pack', 'قاروره' => 'bottle', 'قواير' => 'bottle',
        'carton' => 'carton', 'cartons' => 'carton', 'can' => 'can', 'cans' => 'can', 'piece' => 'piece', 'pieces' => 'piece', 'pcs' => 'piece', 'bag' => 'bag', 'bags' => 'bag',
        'box' => 'box', 'boxes' => 'box', 'bottle' => 'bottle', 'bottles' => 'bottle', 'pack' => 'pack', 'packs' => 'pack', 'packet' => 'pack',
    ];

    private const MEASURE_UNITS = [
        'كيلو' => 'kg', 'كجم' => 'kg', 'كغ' => 'kg', 'كغم' => 'kg', 'kg' => 'kg', 'kilo' => 'kg', 'kilos' => 'kg',
        'جم' => 'g', 'جرام' => 'g', 'غرام' => 'g', 'غم' => 'g', 'غ' => 'g', 'g' => 'g', 'gm' => 'g', 'gr' => 'g', 'gram' => 'g', 'grams' => 'g',
        'لتر' => 'l', 'ليتر' => 'l', 'l' => 'l', 'ltr' => 'l', 'liter' => 'l', 'litre' => 'l', 'liters' => 'l', 'litres' => 'l',
        'مل' => 'ml', 'ملل' => 'ml', 'ملي' => 'ml', 'ml' => 'ml',
    ];

    private const SIZE_WORDS = [
        'كبير' => 'large', 'كبيره' => 'large', 'عائلي' => 'large', 'عائليه' => 'large', 'جامبو' => 'large', 'large' => 'large', 'big' => 'large', 'family' => 'large', 'jumbo' => 'large',
        'صغير' => 'small', 'صغيره' => 'small', 'ميني' => 'small', 'small' => 'small', 'mini' => 'small',
    ];

    /** @return RequestedItem[] */
    public function parse(string $text): array
    {
        $items = [];
        foreach ($this->split($text) as $piece) {
            $item = $this->piece($piece);
            if ($item !== null) {
                $items[] = $item;
            }
        }

        return $items;
    }

    /**
     * Product words that genuinely start with و — never split "بسكويت وافل"
     * into biscuits and "افل".
     */
    private const WAW_WORDS = ['وافل', 'ورق', 'ورد', 'وردي', 'وساده', 'وسائد', 'وجبه', 'وجبات', 'ويفر', 'ولاعه', 'ولاعات', 'وول', 'وايت', 'واقي', 'وعاء', 'وجه', 'وسط', 'وسيط', 'وحده', 'وحدات', 'واحد', 'واحده', 'وزن', 'وايبس', 'ويسكاس', 'ويلنس', 'وانا', 'ودي'];

    /** @return string[] */
    private function split(string $text): array
    {
        $parts = preg_split('/[\n\r;؛,،]+|\.(?=\s|$)|\s+و(?=\s)|\s+and\s+|\s+\+\s+|\s+-\s+/u', $text) ?: [];
        $out = [];
        foreach ($parts as $p) {
            $p = trim($p, " \t.-•*·");
            if ($p === '') {
                continue;
            }
            // "بيبسي وشطه" / "حليب وخبز وبيض": a conjunction glued to the next
            // product. Split before it unless the word itself starts with و.
            $sub = preg_split('/\s+(?=و\p{L}{2,})/u', $p) ?: [$p];
            $merged = [];
            foreach ($sub as $i => $s) {
                $s = trim($s);
                if ($s === '') {
                    continue;
                }
                $first = ArabicText::normalize(explode(' ', $s, 2)[0]);
                $isWawWord = $i > 0 && (in_array($first, self::WAW_WORDS, true) || in_array(mb_substr($first, 1), ['', 'و'], true));
                if ($isWawWord && $merged !== []) {
                    $merged[count($merged) - 1] .= ' '.$s;
                } else {
                    $merged[] = $s;
                }
            }
            foreach ($merged as $s) {
                $out[] = $s;
            }
        }

        return $out;
    }

    /** @return string[] */
    public static function wawWords(): array
    {
        return self::WAW_WORDS;
    }

    /** True when the text carries no list punctuation or conjunctions at all. */
    public static function hasSeparators(string $text): bool
    {
        return (bool) preg_match('/[\n\r;؛,،]|\.\s|\s+و\s+|\s+and\s+|\s+و\p{L}{2,}/u', $text);
    }

    private function piece(string $piece): ?RequestedItem
    {
        $tokens = ArabicText::tokens($piece, dropStopwords: false);
        $quantity = null;
        $unit = null;
        $size = null;
        $attributes = [];
        $nameTokens = [];
        $n = count($tokens);
        $seenName = false;

        for ($i = 0; $i < $n; $i++) {
            $t = $tokens[$i];
            if (isset(self::DUALS[$t])) {
                [$quantity, $unit] = self::DUALS[$t];
                continue;
            }
            if (in_array($t, self::DOZEN, true)) {
                $size ??= '12 pcs';
                continue;
            }
            if (in_array($t, self::VARIANT_WORDS, true) && isset($tokens[$i + 1]) && ArabicText::isNumber($tokens[$i + 1])) {
                $attributes[] = 'مقاس '.$tokens[$i + 1];
                $i++;
                continue;
            }
            if (in_array($t, ArabicText::STOPWORDS, true) && ! isset(self::PACK_UNITS[$t])) {
                continue;
            }
            if (isset(self::SIZE_WORDS[$t])) {
                $size ??= self::SIZE_WORDS[$t];
                continue;
            }
            if ($t === 'حجم' || $t === 'size') {
                continue;
            }
            $number = ArabicText::isNumber($t) ? (float) $t : (self::NUMBER_WORDS[$t] ?? null);
            if ($number !== null) {
                $next = $tokens[$i + 1] ?? null;
                if ($next !== null && isset(self::MEASURE_UNITS[$next])) {
                    $measure = self::MEASURE_UNITS[$next];
                    // "رز 5 كيلو" (after the name) is a pack size; "2 كيلو موز" (before) is how much to buy.
                    if ($seenName) {
                        $size = rtrim(rtrim(number_format($number, 2, '.', ''), '0'), '.').' '.$measure;
                    } else {
                        $quantity = max(1, (int) round($number));
                        $unit = $measure;
                    }
                    $i++;
                    continue;
                }
                if ($next !== null && isset(self::PACK_UNITS[$next])) {
                    $pack = self::PACK_UNITS[$next];
                    // "بيض 30 حبة" (pieces, after the name) is the pack count; "3 علب تونة"
                    // or "مياه 2 كرتون" is how many to buy.
                    if ($seenName && $pack === 'piece') {
                        $size = (int) round($number).' pcs';
                    } else {
                        $quantity = max(1, (int) round($number));
                        $unit = $pack;
                    }
                    $i++;
                    continue;
                }
                if ($quantity === null && ! $seenName) {
                    $quantity = max(1, (int) round($number));
                    continue;
                }
                // A bare trailing number ("بيض 30") is most likely a pack count.
                if ($seenName && $size === null) {
                    $size = (int) $number.' pcs';
                }
                continue;
            }
            if (isset(self::PACK_UNITS[$t])) {
                $unit ??= self::PACK_UNITS[$t];
                continue;
            }
            if (isset(self::MEASURE_UNITS[$t])) {
                // "كيلو موز" with no number = one kilo.
                if (! $seenName && $quantity === null) {
                    $quantity = 1;
                    $unit = self::MEASURE_UNITS[$t];
                }
                continue;
            }
            $nameTokens[] = $t;
            $seenName = true;
        }

        if ($nameTokens === []) {
            return null;
        }

        return new RequestedItem(
            text: mb_substr(trim($piece), 0, 160),
            name: implode(' ', $nameTokens),
            brand: null,
            size: $size,
            quantity: $quantity ?? 1,
            unit: $unit,
            keywords: $this->keywords($nameTokens),
            attributes: $attributes,
        );
    }

    /** @return string[] */
    private function keywords(array $nameTokens): array
    {
        $out = [];
        foreach ($nameTokens as $t) {
            foreach (ArabicText::SYNONYMS[$t] ?? [] as $syn) {
                $out[] = $syn;
            }
        }

        return array_values(array_unique($out));
    }
}
