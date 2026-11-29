<?php

namespace App\Domain\SmartList;

/**
 * Text normalisation for matching Arabic (and English) product names.
 *
 * Shoppers write "موية", "مويه" and "مياه"; merchants write "حليب المراعى" or
 * "حليب المراعي". Folding diacritics, hamza forms, taa marbuta / haa, alef
 * maqsura / yaa, Arabic-Indic digits and the definite article makes those
 * compare equal without a dictionary.
 */
final class ArabicText
{
    private const DIACRITICS = '/[\x{0610}-\x{061A}\x{064B}-\x{065F}\x{0670}\x{06D6}-\x{06ED}\x{0640}]/u';

    private const DIGITS = ['٠' => '0', '١' => '1', '٢' => '2', '٣' => '3', '٤' => '4', '٥' => '5', '٦' => '6', '٧' => '7', '٨' => '8', '٩' => '9',
        '۰' => '0', '۱' => '1', '۲' => '2', '۳' => '3', '۴' => '4', '۵' => '5', '۶' => '6', '۷' => '7', '۸' => '8', '۹' => '9'];

    private const LETTERS = ['أ' => 'ا', 'إ' => 'ا', 'آ' => 'ا', 'ٱ' => 'ا', 'ى' => 'ي', 'ة' => 'ه', 'ؤ' => 'و', 'ئ' => 'ي', 'ک' => 'ك', 'گ' => 'ك', 'ی' => 'ي'];

    /** Words that carry no product meaning in either language. */
    public const STOPWORDS = ['و', 'او', 'مع', 'من', 'في', 'على', 'عن', 'الى', 'ال', 'لي', 'لو', 'سمحت', 'ابغى', 'ابغي', 'ابي', 'ابا', 'ودي', 'حابب', 'اريد', 'هات', 'عطني', 'اعطني', 'جيب', 'جب',
        'نوع', 'اي', 'حق', 'حقت', 'حبه', 'حبات', 'حبتين', 'علبه', 'علب', 'علبتين', 'كرتون', 'كرتونين', 'كراتين', 'كيس', 'اكياس', 'كيسين', 'قطعه', 'قطع', 'باكيت', 'باكت', 'عبوه', 'عبوات',
        'the', 'a', 'an', 'of', 'and', 'or', 'with', 'for', 'in', 'by', 'from', 'to', 'at', 'i', 'want', 'need', 'get', 'me', 'please', 'some', 'any', 'kind', 'type', 'piece', 'pieces', 'pcs', 'pc', 'can', 'cans',
        'carton', 'cartons', 'box', 'boxes', 'bag', 'bags', 'bottle', 'bottles', 'pack', 'packs', 'packet', 'x'];

    /** Unit words that describe size, not the product. */
    public const UNIT_WORDS = ['كجم', 'كيلو', 'كغ', 'كغم', 'جم', 'جرام', 'غرام', 'غم', 'غ', 'لتر', 'ليتر', 'مل', 'ملل', 'ملي', 'حبه', 'kg', 'kilo', 'kilos', 'g', 'gm', 'gr', 'gram', 'grams',
        'l', 'ltr', 'liter', 'litre', 'liters', 'litres', 'ml', 'pcs', 'pc'];

    /** Colloquial → the words merchants actually print on products. */
    public const SYNONYMS = [
        'مويه' => ['ماء', 'مياه', 'water'], 'مويا' => ['ماء', 'مياه', 'water'], 'موية' => ['ماء', 'مياه', 'water'], 'ميه' => ['ماء', 'مياه', 'water'], 'ماي' => ['ماء', 'مياه', 'water'],
        'ماء' => ['مياه', 'water'], 'مياه' => ['ماء', 'water'],
        'رز' => ['ارز', 'rice'], 'ارز' => ['رز', 'rice'],
        'عيش' => ['خبز', 'ارز', 'bread'], 'خبز' => ['bread', 'توست'],
        'لبن' => ['laban', 'حليب'], 'حليب' => ['milk'],
        'بيض' => ['eggs', 'egg'],
        'طماط' => ['طماطم', 'tomato'], 'طماطم' => ['tomato', 'طماط'], 'بندوره' => ['طماطم', 'tomato'],
        'بطاط' => ['بطاطس', 'potato'], 'بطاطس' => ['potato'],
        'موز' => ['banana'], 'تفاح' => ['apple'], 'برتقال' => ['orange'], 'ليمون' => ['lemon'],
        'زيت' => ['oil'], 'سكر' => ['sugar'], 'ملح' => ['salt'], 'دقيق' => ['flour', 'طحين'], 'طحين' => ['flour', 'دقيق'],
        'شاهي' => ['شاي', 'tea'], 'شاي' => ['tea'], 'قهوه' => ['coffee'], 'نسكافيه' => ['nescafe', 'coffee'],
        'تونه' => ['tuna'], 'دجاج' => ['chicken'], 'لحم' => ['meat', 'beef'],
        'مناديل' => ['tissue', 'tissues', 'محارم'], 'محارم' => ['مناديل', 'tissue'],
        'صابون' => ['soap'], 'شامبو' => ['shampoo'], 'معجون' => ['toothpaste'],
        'جبن' => ['جبنه', 'cheese'], 'جبنه' => ['جبن', 'cheese'],
        'زبادي' => ['yogurt', 'yoghurt', 'روب'], 'روب' => ['زبادي', 'yogurt'],
        'عصير' => ['juice'], 'كولا' => ['cola'], 'كوكاكولا' => ['كوكا', 'coca', 'cola'],
        'مكرونه' => ['معكرونه', 'pasta', 'spaghetti'], 'معكرونه' => ['مكرونه', 'pasta'],
        'حفاظات' => ['حفاضات', 'diapers'], 'حفاضات' => ['diapers', 'حفاظات'],
        'اكل' => ['طعام', 'food'], 'طعام' => ['اكل', 'food'], 'food' => ['طعام', 'اكل'],
        'زباله' => ['نفايات', 'قمامه', 'garbage', 'trash'], 'قمامه' => ['نفايات', 'زباله', 'garbage'], 'نفايات' => ['زباله', 'garbage', 'trash'],
        'نودلز' => ['شعيريه', 'noodles', 'اندومي'], 'اندومي' => ['indomie', 'نودلز'],
        // Brands as shoppers type them, in both scripts.
        'مراعي' => ['almarai'], 'almarai' => ['مراعي'], 'نادك' => ['nadec'], 'nadec' => ['نادك'], 'صافي' => ['alsafi', 'safi'],
        'بيبسي' => ['pepsi'], 'pepsi' => ['بيبسي'], 'بامبرز' => ['pampers'], 'pampers' => ['بامبرز'], 'نوتيلا' => ['nutella'], 'nutella' => ['نوتيلا'],
        'ليبتون' => ['lipton'], 'lipton' => ['ليبتون'], 'نسكافيه' => ['nescafe', 'coffee'], 'nescafe' => ['نسكافيه'],
        'تايد' => ['tide'], 'tide' => ['تايد'], 'ديتول' => ['dettol'], 'dettol' => ['ديتول'], 'كيري' => ['kiri'], 'kiri' => ['كيري'],
        'اوريو' => ['oreo'], 'oreo' => ['اوريو'], 'جالكسي' => ['galaxy', 'جالاكسي'], 'جالاكسي' => ['galaxy', 'جالكسي'], 'galaxy' => ['جالكسي', 'جالاكسي'],
        'هاينز' => ['heinz'], 'heinz' => ['هاينز'], 'كلوركس' => ['clorox'], 'clorox' => ['كلوركس'], 'فيري' => ['fairy'], 'fairy' => ['فيري'],
        'سيجنال' => ['signal'], 'signal' => ['سيجنال'], 'بوك' => ['puck'], 'puck' => ['بوك'], 'كرافت' => ['kraft'], 'kraft' => ['كرافت'],
        'ماجي' => ['maggi'], 'maggi' => ['ماجي'], 'عافيه' => ['afia'], 'afia' => ['عافيه'], 'ابوكاس' => ['ابو', 'كاس'],
        // English requests against Arabic-only product names.
        'water' => ['مياه', 'ماء'], 'milk' => ['حليب'], 'laban' => ['لبن'], 'eggs' => ['بيض'], 'egg' => ['بيض'], 'rice' => ['ارز', 'رز'],
        'bread' => ['خبز'], 'toast' => ['توست'], 'tuna' => ['تونه'], 'oil' => ['زيت'], 'olive' => ['زيتون'], 'sugar' => ['سكر'], 'salt' => ['ملح'],
        'chicken' => ['دجاج'], 'meat' => ['لحم'], 'beef' => ['لحم', 'بقري'], 'fish' => ['سمك'], 'shrimp' => ['روبيان', 'ربيان'],
        'tomato' => ['طماطم'], 'tomatoes' => ['طماطم'], 'potato' => ['بطاطس', 'بطاطا'], 'potatoes' => ['بطاطس', 'بطاطا'], 'onion' => ['بصل'],
        'cucumber' => ['خيار'], 'carrot' => ['جزر'], 'banana' => ['موز'], 'bananas' => ['موز'], 'apple' => ['تفاح'], 'apples' => ['تفاح'],
        'orange' => ['برتقال'], 'lemon' => ['ليمون'], 'dates' => ['تمر'], 'cheese' => ['جبن', 'جبنه'], 'yogurt' => ['زبادي'], 'butter' => ['زبده'],
        'juice' => ['عصير'], 'tea' => ['شاي'], 'coffee' => ['قهوه'], 'honey' => ['عسل'], 'flour' => ['دقيق', 'طحين'], 'pasta' => ['مكرونه', 'معكرونه'],
        'noodles' => ['نودلز', 'شعيريه'], 'tissues' => ['مناديل'], 'tissue' => ['مناديل'], 'wipes' => ['مناديل'], 'diapers' => ['حفاضات'], 'diaper' => ['حفاضات'],
        'shampoo' => ['شامبو'], 'soap' => ['صابون'], 'toothpaste' => ['معجون'], 'detergent' => ['منظف', 'مسحوق'], 'bleach' => ['مبيض'],
        'chips' => ['شيبس'], 'chocolate' => ['شوكولاته'], 'biscuits' => ['بسكويت'], 'biscuit' => ['بسكويت'], 'ketchup' => ['كاتشب'], 'mayonnaise' => ['مايونيز'],
    ];

    public static function normalize(string $text): string
    {
        $t = mb_strtolower(trim($text));
        $t = strtr($t, self::DIGITS);
        $t = preg_replace(self::DIACRITICS, '', $t) ?? $t;
        $t = strtr($t, self::LETTERS);
        // Punctuation → space; keep letters, digits, a decimal point between digits.
        $t = preg_replace('/(?<=\d)[,،](?=\d)/u', '.', $t) ?? $t;
        $t = preg_replace('/[^\p{L}\p{N}\s.]/u', ' ', $t) ?? $t;
        $t = preg_replace('/(?<!\d)\.|\.(?!\d)/u', ' ', $t) ?? $t;
        // "2لتر" → "2 لتر", "500جم" → "500 جم" so the number and unit are separate tokens.
        $t = preg_replace('/(\d)(\p{L})/u', '$1 $2', $t) ?? $t;
        $t = preg_replace('/(\p{L})(\d)/u', '$1 $2', $t) ?? $t;

        return trim(preg_replace('/\s+/u', ' ', $t) ?? $t);
    }

    /** Normalised word tokens with the definite article stripped. */
    public static function tokens(string $text, bool $dropStopwords = true): array
    {
        $out = [];
        foreach (explode(' ', self::normalize($text)) as $w) {
            if ($w === '') {
                continue;
            }
            // "والخبز" → "خبز", "بالتونة" → "تونة", "للقطط" → "قطط": a conjunction
            // or preposition glued to the article and the word.
            if (mb_strlen($w) > 4 && preg_match('/^(?:وال|بال|كال|فال)/u', $w)) {
                $w = mb_substr($w, 3);
            } elseif (mb_strlen($w) > 4 && str_starts_with($w, 'لل')) {
                $w = mb_substr($w, 2);
            } elseif (mb_strlen($w) > 3 && str_starts_with($w, 'ال')) {
                $w = mb_substr($w, 2);
            } elseif (mb_strlen($w) > 3 && str_starts_with($w, 'و') && ! isset(self::SYNONYMS[$w])) {
                // "وحليب" → "حليب", "وشطه" → "شطه": a glued conjunction. Words that
                // really start with و (وافل, ورق) are known to the parser's list.
                $bare = mb_substr($w, 1);
                if (isset(self::SYNONYMS[$bare]) || ! in_array($w, HeuristicListParser::wawWords(), true)) {
                    $w = $bare;
                }
            }
            if ($dropStopwords && in_array($w, self::STOPWORDS, true)) {
                continue;
            }
            $out[] = $w;
        }

        return array_values(array_unique($out));
    }

    /** Is this (normalised) token a plain number? */
    public static function isNumber(string $token): bool
    {
        return (bool) preg_match('/^\d+(\.\d+)?$/', $token);
    }

    /**
     * Two normalised tokens name the same word: identical (also after
     * collapsing a doubled letter: حلييب/حليب), one a ≥4-char prefix of the
     * other (طماط/طماطم, tomato/tomatoes), or — for words of five letters or
     * more — one typo apart. Short words get no typo tolerance: تايد is not
     * رايد and بيبي is not بيبسي.
     */
    public static function similar(string $a, string $b): bool
    {
        if ($a === $b) {
            return true;
        }
        $a = preg_replace('/(\p{L})\1+/u', '$1', $a) ?? $a;
        $b = preg_replace('/(\p{L})\1+/u', '$1', $b) ?? $b;
        if ($a === $b) {
            return true;
        }
        $la = mb_strlen($a);
        $lb = mb_strlen($b);
        if ($la < 3 || $lb < 3) {
            return false;
        }
        $short = $la <= $lb ? $a : $b;
        $long = $la <= $lb ? $b : $a;
        // A prefix only counts when what follows is a short ending (tomato→tomatoes,
        // طماط→طماطم), not a whole other word (water→watermelon).
        if (mb_strlen($short) >= 4 && mb_strlen($long) - mb_strlen($short) <= 3 && str_starts_with($long, $short)) {
            return true;
        }
        if (min($la, $lb) >= 5 && abs($la - $lb) <= 1) {
            return levenshtein(self::ascii($a), self::ascii($b)) <= 1;
        }

        return false;
    }

    /** levenshtein() is byte based; map each multibyte char to one byte first. */
    private static function ascii(string $s): string
    {
        static $map = [];
        $out = '';
        foreach (preg_split('//u', $s, -1, PREG_SPLIT_NO_EMPTY) ?: [] as $ch) {
            if (! isset($map[$ch])) {
                $map[$ch] = chr(32 + (count($map) % 200));
            }
            $out .= $map[$ch];
        }

        return $out;
    }
}
