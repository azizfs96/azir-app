<?php

namespace Tests\Unit;

use App\Domain\SmartList\ArabicText;
use App\Domain\SmartList\HeuristicListParser;
use App\Domain\SmartList\ShoppingListMatcher;
use PHPUnit\Framework\TestCase;

/** The text layer under the smart list: normalisation, the fallback parser, size parsing. */
class SmartListParsingTest extends TestCase
{
    public function test_arabic_normalisation_folds_spelling_variants(): void
    {
        $this->assertSame(ArabicText::normalize('حليب المراعى'), ArabicText::normalize('حليب المراعي'));
        $this->assertSame('مويه', ArabicText::normalize('مُويَة'));
        $this->assertSame('2 لتر', ArabicText::normalize('٢لتر'));
        $this->assertSame(['حليب', 'مراعي'], ArabicText::tokens('أبغى حليب المراعي'));
        $this->assertSame(['حليب', 'خبز'], ArabicText::tokens('حليب والخبز'));
        $this->assertSame(['بسكويت', 'وافل'], ArabicText::tokens('بسكويت وافل'));
        $this->assertSame(['تونه', 'قطط'], ArabicText::tokens('بالتونة للقطط'));
        $this->assertTrue(ArabicText::similar('tomato', 'tomatoes'));
        $this->assertTrue(ArabicText::similar('نسكافيه', 'نسكافية'));
        $this->assertTrue(ArabicText::similar('طماطم', 'طماطه'));
        $this->assertTrue(ArabicText::similar('حلييب', 'حليب'), 'a doubled letter is a typo');
        $this->assertTrue(ArabicText::similar('طماط', 'طماطم'), 'a 4-letter prefix with a short ending');
        $this->assertFalse(ArabicText::similar('water', 'watermelon'), 'a prefix of a whole other word');
        $this->assertFalse(ArabicText::similar('تايد', 'رايد'), 'no typo tolerance for 4-letter words');
        $this->assertFalse(ArabicText::similar('بيبسي', 'بيبي'));
        $this->assertFalse(ArabicText::similar('زيت', 'زبد'));
        $this->assertFalse(ArabicText::similar('موز', 'موية'));
    }

    public function test_heuristic_parser_reads_saudi_phrasings(): void
    {
        $p = new HeuristicListParser;

        $items = $p->parse('أبي حليب المراعي الكبير، هات لي كرتونين موية، ثلاث حبات تونة، رز أبو كاس خمسة كيلو، كيلوين طماطم، مناديل فاين حجم كبير، أي نوع زيت زيتون');
        $this->assertCount(7, $items);

        $this->assertSame('حليب مراعي', $items[0]->name);
        $this->assertSame('large', $items[0]->size);

        $this->assertSame(2, $items[1]->quantity);
        $this->assertSame('carton', $items[1]->unit);
        $this->assertContains('مياه', $items[1]->keywords);

        $this->assertSame(3, $items[2]->quantity);
        $this->assertSame('piece', $items[2]->unit);
        $this->assertSame('تونه', $items[2]->name);

        $this->assertSame('5 kg', $items[3]->size);
        $this->assertSame(1, $items[3]->quantity);

        $this->assertSame(2, $items[4]->quantity);
        $this->assertSame('kg', $items[4]->unit);
        $this->assertSame('طماطم', $items[4]->name);

        $this->assertSame('مناديل فاين', $items[5]->name);
        $this->assertSame('large', $items[5]->size);

        $this->assertSame('زيت زيتون', $items[6]->name);
    }

    public function test_heuristic_parser_splits_glued_conjunctions_only_without_separators(): void
    {
        $p = new HeuristicListParser;

        $names = array_map(fn ($i) => $i->name, $p->parse('حليب وخبز وبيض'));
        $this->assertSame(['حليب', 'خبز', 'بيض'], $names);

        $names = array_map(fn ($i) => $i->name, $p->parse('بسكويت وافل، حليب'));
        $this->assertSame(['بسكويت وافل', 'حليب'], $names);

        $names = array_map(fn ($i) => $i->name, $p->parse("2 cartons of water\nalmarai milk 2 l and 30 eggs"));
        $this->assertSame(['water', 'almarai milk', 'eggs'], $names);
    }

    public function test_size_parsing_normalises_to_base_units(): void
    {
        $this->assertSame(['kind' => 'volume', 'value' => 2000.0], ShoppingListMatcher::parseSize('2 لتر'));
        $this->assertSame(['kind' => 'volume', 'value' => 2000.0], ShoppingListMatcher::parseSize('2 L'));
        $this->assertSame(['kind' => 'mass', 'value' => 5000.0], ShoppingListMatcher::parseSize('5 كجم'));
        $this->assertSame(['kind' => 'mass', 'value' => 170.0], ShoppingListMatcher::parseSize('170 جم'));
        $this->assertSame(['kind' => 'volume', 'value' => 330.0], ShoppingListMatcher::parseSize('40 × 330 مل'));
        $this->assertSame(['kind' => 'count', 'value' => 30.0], ShoppingListMatcher::parseSize('30 حبة'));
        $this->assertSame(['kind' => 'count', 'value' => 30.0], ShoppingListMatcher::parseSize('30 pcs'));
        $this->assertNull(ShoppingListMatcher::parseSize('كبير'));
        $this->assertNull(ShoppingListMatcher::parseSize(''));
    }
}
