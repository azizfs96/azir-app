<?php

namespace Tests\Feature;

use App\Models\AiUsageLog;
use App\Models\BookingSettings;
use App\Models\CatalogCategory;
use App\Models\CatalogProduct;
use App\Models\MenuCategory;
use App\Models\MenuItem;
use App\Models\Merchant;
use App\Models\Store;
use App\Support\TenantContext;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Http\Client\ConnectionException;
use Illuminate\Http\Client\Request as ClientRequest;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Tests\TestCase;

/**
 * The AI shopping list: one free-text list in, the store's matching products
 * out — with the language model reading the text and OUR database answering
 * with prices, stock and ids.
 */
class SmartListTest extends TestCase
{
    use RefreshDatabase;

    private Store $store;

    /** @var array<string, MenuItem> */
    private array $p = [];

    protected function setUp(): void
    {
        parent::setUp();
        Cache::flush();
        config(['services.openai.key' => 'sk-test', 'services.openai.model' => 'gpt-4.1-mini']);

        $merchant = Merchant::factory()->create(['status' => 'approved']);
        app(TenantContext::class)->setTenant($merchant);
        $this->store = Store::factory()->create(['merchant_id' => $merchant->id, 'business_type' => 'supermarket', 'is_published' => true]);
        BookingSettings::create(array_merge(BookingSettings::defaults(), [
            'store_id' => $this->store->id, 'order_pickup' => false, 'order_dine_in' => false, 'order_delivery' => true, 'order_curbside' => false,
        ]));

        $dairy = CatalogCategory::findOrCreateByName('الألبان');
        $almarai2 = CatalogProduct::create(['external_id' => 'c1', 'name_ar' => 'حليب المراعي كامل الدسم', 'brand' => 'المراعي', 'unit' => '2 لتر', 'catalog_category_id' => $dairy->id, 'barcode' => '6281007011112']);
        $almarai1 = CatalogProduct::create(['external_id' => 'c2', 'name_ar' => 'حليب المراعي كامل الدسم', 'brand' => 'المراعي', 'unit' => '1 لتر', 'catalog_category_id' => $dairy->id]);
        $nadec2 = CatalogProduct::create(['external_id' => 'c3', 'name_ar' => 'حليب نادك طازج', 'brand' => 'نادك', 'unit' => '2 لتر', 'catalog_category_id' => $dairy->id]);

        $cat = MenuCategory::create(['store_id' => $this->store->id, 'name_ar' => 'بقالة']);
        $mk = fn (string $key, array $attrs) => $this->p[$key] = MenuItem::create($attrs + ['store_id' => $this->store->id, 'menu_category_id' => $cat->id, 'price' => 10]);

        $mk('milk2', ['name_ar' => 'حليب المراعي كامل الدسم', 'name_en' => 'Almarai Full Fat Milk', 'unit' => '2 لتر', 'price' => 12, 'catalog_product_id' => $almarai2->id]);
        $mk('milk1', ['name_ar' => 'حليب المراعي كامل الدسم', 'name_en' => 'Almarai Full Fat Milk', 'unit' => '1 لتر', 'price' => 6.5, 'catalog_product_id' => $almarai1->id]);
        $mk('nadec2', ['name_ar' => 'حليب نادك طازج', 'name_en' => 'Nadec Fresh Milk', 'unit' => '2 لتر', 'price' => 11, 'catalog_product_id' => $nadec2->id]);
        $mk('rice5', ['name_ar' => 'أرز أبو كاس بسمتي', 'name_en' => 'Abu Kass Basmati Rice', 'unit' => '5 كجم', 'price' => 52]);
        $mk('rice10', ['name_ar' => 'أرز أبو كاس بسمتي', 'name_en' => 'Abu Kass Basmati Rice', 'unit' => '10 كجم', 'price' => 99]);
        $mk('oil', ['name_ar' => 'زيت عافية دوار الشمس', 'name_en' => 'Afia Sunflower Oil', 'unit' => '1.5 لتر', 'price' => 24.95]);
        $mk('olive', ['name_ar' => 'زيت زيتون الجوف بكر', 'name_en' => 'Al Jouf Olive Oil', 'unit' => '750 مل', 'price' => 39]);
        $mk('tunaGoody', ['name_ar' => 'تونة قودي قطع خفيفة', 'name_en' => 'Goody Light Tuna', 'unit' => '170 جم', 'price' => 7.5, 'stock_quantity' => 0]);
        $mk('tunaRio', ['name_ar' => 'تونة ريو ماري', 'name_en' => 'Rio Mare Tuna', 'unit' => '160 جم', 'price' => 9.25, 'stock_quantity' => 40]);
        $mk('banana', ['name_ar' => 'موز', 'name_en' => 'Banana', 'unit' => '1 كجم', 'price' => 5.95]);
        $mk('toast', ['name_ar' => 'خبز توست أبيض', 'name_en' => 'White Toast Bread', 'unit' => '600 جم', 'price' => 6.95]);
        $mk('eggs', ['name_ar' => 'بيض أبيض', 'name_en' => 'White Eggs', 'unit' => '30 حبة', 'price' => 19.5]);
        $mk('water', ['name_ar' => 'مياه نوفا', 'name_en' => 'Nova Water', 'unit' => '40 × 330 مل', 'price' => 16]);
        $mk('tomato', ['name_ar' => 'طماطم', 'name_en' => 'Tomato', 'unit' => '1 كجم', 'price' => 4.5]);
        // Made OF rice, cheaper than any rice bag — must never outrank the bags for "أرز".
        $mk('noodles', ['name_ar' => 'شعيرية أرز', 'name_en' => 'Rice Vermicelli', 'unit' => '200 جم', 'price' => 3]);
        $mk('plainRice', ['name_ar' => 'أرز مصري', 'name_en' => 'Egyptian Rice', 'unit' => '1 كجم', 'price' => 8]);
        $mk('catTuna', ['name_ar' => 'ويسكاس طعام رطب للقطط بالتونة', 'name_en' => 'Whiskas Cat Food Tuna', 'unit' => '85 جم', 'price' => 2]);
        $mk('diaper4', ['name_ar' => 'بامبرز حفاضات مقاس 4 عبوة 44 حفاض', 'name_en' => 'Pampers Diapers Size 4 44 pcs', 'price' => 60]);
        $mk('diaper5', ['name_ar' => 'بامبرز حفاضات مقاس 5 عبوة 40 حفاض', 'name_en' => 'Pampers Diapers Size 5 40 pcs', 'price' => 62]);
        $indomie = CatalogProduct::create(['external_id' => 'c4', 'name_ar' => 'اندومي شعيرية بنكهة الدجاج', 'brand' => 'اندومي', 'unit' => '70 جم']);
        $mk('indomie', ['name_ar' => 'اندومي شعيرية بنكهة الدجاج', 'name_en' => 'Indomie Chicken Noodles', 'unit' => '70 جم', 'price' => 1.5, 'catalog_product_id' => $indomie->id]);
        $mk('appleDrink', ['name_ar' => 'مشروب شعير بنكهة التفاح', 'name_en' => 'Apple Flavoured Malt Drink', 'unit' => '330 مل', 'price' => 3]);
        $mk('apple', ['name_ar' => 'تفاح أحمر', 'name_en' => 'Red Apple', 'unit' => '1 كجم', 'price' => 8.95]);
        $mk('pepsi', ['name_ar' => 'بيبسي', 'name_en' => 'Pepsi', 'unit' => '330 مل', 'price' => 2.5]);
        $mk('hotSauce', ['name_ar' => 'شطة حارة', 'name_en' => 'Hot Sauce', 'unit' => '88 مل', 'price' => 6]);
        $mk('waffle', ['name_ar' => 'بسكويت وافل بالشوكولاتة', 'name_en' => 'Chocolate Waffle Biscuits', 'unit' => '50 جم', 'price' => 4]);
        $mk('inactive', ['name_ar' => 'حليب السعودية', 'unit' => '2 لتر', 'is_active' => false]);

        app(TenantContext::class)->setTenant(null);
        $this->app->forgetInstance(TenantContext::class);
    }

    private function url(): string
    {
        return "/api/v1/stores/{$this->store->public_token}/smart-list";
    }

    private function ai(string $text, ?string $brand = null, ?string $size = null, int $qty = 1, ?string $unit = 'piece', array $keywords = [], ?string $original = null): array
    {
        return ['original_text' => $original ?? $text, 'product_name' => $text, 'brand' => $brand, 'size' => $size, 'quantity' => $qty, 'unit' => $unit, 'attributes' => [], 'keywords' => $keywords];
    }

    private function fakeAi(array $items, int $in = 420, int $out = 310): void
    {
        Http::fake(['api.openai.com/*' => Http::response([
            'choices' => [['message' => ['content' => json_encode(['items' => $items], JSON_UNESCAPED_UNICODE)]]],
            'usage' => ['prompt_tokens' => $in, 'completion_tokens' => $out],
        ])]);
    }

    /** @return array<int, array> the matches' item ids */
    private function ids(array $rows): array
    {
        return array_map(fn ($m) => $m['item']['id'], $rows);
    }

    // -- the happy path -------------------------------------------------------

    public function test_arabic_list_is_interpreted_once_and_matched_against_store_products(): void
    {
        $this->fakeAi([
            $this->ai('حليب', 'المراعي', '2 L', 1, 'piece', ['حليب', 'milk'], 'حليب المراعي 2 لتر'),
            $this->ai('أرز', 'أبو كاس', '5 kg', 1, 'bag', ['أرز', 'رز', 'rice'], 'رز أبو كاس 5 كيلو'),
            $this->ai('زيت', 'عافية', null, 1, null, ['زيت', 'oil'], 'زيت عافية'),
            $this->ai('تونة', null, null, 3, 'can', ['تونة', 'tuna'], '3 علب تونة'),
            $this->ai('موز', null, null, 2, 'kg', ['موز', 'banana'], '2 كيلو موز'),
            $this->ai('خبز توست', null, null, 1, 'piece', ['توست', 'toast', 'bread'], 'خبز توست'),
            $this->ai('بيض', null, '30 pcs', 1, 'pack', ['بيض', 'eggs'], 'بيض 30 حبة'),
            $this->ai('مياه', null, null, 2, 'carton', ['مياه', 'ماء', 'water'], 'مياه 2 كرتون'),
        ]);

        $text = 'أبغى حليب المراعي 2 لتر، رز أبو كاس 5 كيلو، زيت عافية، 3 علب تونة، 2 كيلو موز، خبز توست، بيض 30 حبة، ومياه 2 كرتون.';
        $res = $this->postJson($this->url(), ['text' => $text])->assertOk();

        $this->assertSame('ai', $res->json('source'));
        $this->assertFalse($res->json('cached'));
        $this->assertNull($res->json('notice'));
        $this->assertSame(8, $res->json('summary.total'));
        $this->assertSame(8, $res->json('summary.matched'));

        $items = collect($res->json('items'))->keyBy(fn ($r) => $r['request']['name']);

        // 1. Brand + size: the 2 L Almarai first and high; 1 L is a size alternative, Nadec a brand alternative.
        $milk = $items['حليب'];
        $this->assertSame('matched', $milk['status']);
        $this->assertSame($this->p['milk2']->id, $milk['matches'][0]['item']['id']);
        $this->assertSame('high', $milk['matches'][0]['confidence']);
        $this->assertSame($this->p['milk2']->id, $milk['suggested_item_id']);
        $this->assertEquals(12.0, $milk['matches'][0]['item']['price'], 'price comes from menu_items');
        $alts = collect($milk['alternatives'])->keyBy(fn ($a) => $a['item']['id']);
        $this->assertSame('size', $alts[$this->p['milk1']->id]['reason']);
        $this->assertSame('brand', $alts[$this->p['nadec2']->id]['reason']);
        $this->assertNotContains($this->p['milk1']->id, $this->ids($milk['matches']), 'a different size is never a match');

        // 2. Size discriminates between the two rice bags.
        $rice = $items['أرز'];
        $this->assertSame([$this->p['rice5']->id], $this->ids($rice['matches']));
        $this->assertSame($this->p['rice10']->id, $rice['alternatives'][0]['item']['id']);
        $this->assertSame('size', $rice['alternatives'][0]['reason']);

        // 3. Brand only.
        $this->assertSame($this->p['oil']->id, $items['زيت']['matches'][0]['item']['id']);
        $this->assertSame('high', $items['زيت']['matches'][0]['confidence']);
        $this->assertContains($this->p['olive']->id, $this->ids($items['زيت']['alternatives']), 'another brand of oil is offered as an alternative, not a match');

        // 4. No brand: both tunas come back; the sold-out one is flagged, the available one is suggested first.
        $tuna = $items['تونة'];
        $this->assertSame('matched', $tuna['status']);
        $this->assertSame(3, $tuna['request']['quantity']);
        $this->assertSame($this->p['tunaRio']->id, $tuna['matches'][0]['item']['id']);
        $goody = collect($tuna['matches'])->firstWhere('item.id', $this->p['tunaGoody']->id);
        $this->assertNotNull($goody);
        $this->assertFalse($goody['item']['in_stock']);

        // 5. Loose produce by weight, counts, cartons.
        $this->assertSame($this->p['banana']->id, $items['موز']['matches'][0]['item']['id']);
        $this->assertSame(2, $items['موز']['request']['quantity']);
        $this->assertSame($this->p['toast']->id, $items['خبز توست']['matches'][0]['item']['id']);
        $this->assertSame($this->p['eggs']->id, $items['بيض']['matches'][0]['item']['id']);
        $this->assertSame('high', $items['بيض']['matches'][0]['confidence'], '30 حبة matches the 30-pack');
        $this->assertSame($this->p['water']->id, $items['مياه']['matches'][0]['item']['id']);

        // One model call, carrying the customer's words and nothing from the catalogue.
        Http::assertSentCount(1);
        Http::assertSent(function (ClientRequest $req) use ($text) {
            $data = $req->data();
            $payload = json_encode($data, JSON_UNESCAPED_UNICODE);

            return str_contains($req->url(), 'api.openai.com')
                && $req->hasHeader('Authorization', 'Bearer sk-test')
                && $data['messages'][1]['content'] === $text
                && ! str_contains($payload, 'ريو ماري')
                && ! str_contains($payload, 'نوفا')
                && $data['response_format']['json_schema']['strict'] === true
                && $data['model'] === 'gpt-4.1-mini';
        });

        // Usage is logged with a cost estimate.
        $log = AiUsageLog::query()->first();
        $this->assertNotNull($log);
        $this->assertSame('ok', $log->status);
        $this->assertSame(420, $log->prompt_tokens);
        $this->assertSame(8, $log->items);
        $this->assertEqualsWithDelta(420 * 0.40 / 1e6 + 310 * 1.60 / 1e6, (float) $log->cost_usd, 1e-6);
        $this->assertSame($this->store->id, $log->store_id);
    }

    public function test_same_list_again_is_served_from_cache_without_a_second_model_call(): void
    {
        $this->fakeAi([$this->ai('موز', null, null, 2, 'kg', ['banana'])]);

        $this->postJson($this->url(), ['text' => 'كيلوين موز'])->assertOk()->assertJsonPath('cached', false);
        $this->postJson($this->url(), ['text' => ' كيلوين   موز '])->assertOk()->assertJsonPath('cached', true)
            ->assertJsonPath('items.0.matches.0.item.id', $this->p['banana']->id);

        Http::assertSentCount(1);
        $this->assertSame(1, AiUsageLog::query()->count());
    }

    public function test_without_a_brand_all_brands_are_matches(): void
    {
        $this->fakeAi([$this->ai('حليب', null, '2 L', 1, 'piece', ['milk'])]);

        $res = $this->postJson($this->url(), ['text' => 'حليب 2 لتر'])->assertOk();
        $ids = $this->ids($res->json('items.0.matches'));

        $this->assertContains($this->p['milk2']->id, $ids);
        $this->assertContains($this->p['nadec2']->id, $ids);
        $this->assertNotContains($this->p['milk1']->id, $ids);
        $this->assertNotContains($this->p['inactive']->id, $ids, 'inactive products never surface');
        $this->assertSame('high', $res->json('items.0.matches.0.confidence'));
    }

    public function test_requested_brand_wins_and_other_brands_become_alternatives(): void
    {
        $this->fakeAi([$this->ai('حليب', 'نادك', null, 1, 'piece', ['milk'])]);

        $res = $this->postJson($this->url(), ['text' => 'حليب نادك'])->assertOk();

        $this->assertSame([$this->p['nadec2']->id], $this->ids($res->json('items.0.matches')));
        $alts = $this->ids($res->json('items.0.alternatives'));
        $this->assertContains($this->p['milk2']->id, $alts);
        $this->assertContains($this->p['milk1']->id, $alts);
        $this->assertSame('brand', $res->json('items.0.alternatives.0.reason'));
    }

    public function test_only_sold_out_matches_is_reported_as_unavailable(): void
    {
        $this->fakeAi([$this->ai('تونة', 'قودي', null, 2, 'can', ['tuna'])]);

        $res = $this->postJson($this->url(), ['text' => 'علبتين تونة قودي'])->assertOk();

        $this->assertSame('unavailable', $res->json('items.0.status'));
        $this->assertSame($this->p['tunaGoody']->id, $res->json('items.0.matches.0.item.id'));
        $this->assertNull($res->json('items.0.suggested_item_id'));
        $this->assertContains($this->p['tunaRio']->id, $this->ids($res->json('items.0.alternatives')), 'another brand is offered separately');
        $this->assertSame(1, $res->json('summary.unavailable'));
    }

    public function test_unrelated_products_are_not_matched_by_category(): void
    {
        $this->fakeAi([
            $this->ai('شامبو', 'هيد اند شولدرز', null, 1, 'bottle', ['shampoo']),
            $this->ai('حليب', 'المراعي', null, 1, 'piece', ['milk']),
        ]);

        $res = $this->postJson($this->url(), ['text' => 'شامبو هيد اند شولدرز، حليب المراعي'])->assertOk();

        $this->assertSame('unmatched', $res->json('items.0.status'));
        $this->assertSame([], $res->json('items.0.matches'));
        $this->assertSame([], $res->json('items.0.alternatives'));
        $this->assertSame(1, $res->json('summary.unmatched'));
        $this->assertSame(1, $res->json('summary.matched'));
    }

    public function test_a_bare_product_word_ranks_the_product_itself_above_things_made_of_it(): void
    {
        config(['services.openai.key' => null]);

        $ids = $this->ids($this->postJson($this->url(), ['text' => 'ارز'])->assertOk()->json('items.0.matches'));

        $bags = [$this->p['rice5']->id, $this->p['rice10']->id, $this->p['plainRice']->id];
        $this->assertEqualsCanonicalizing($bags, array_slice($ids, 0, 3), 'the rice bags come first');
        $this->assertSame($this->p['noodles']->id, $ids[3], 'rice noodles are still offered, but after every bag');
    }

    public function test_pet_food_never_answers_a_grocery_request_unless_asked_for(): void
    {
        config(['services.openai.key' => null]);

        $tuna = $this->postJson($this->url(), ['text' => 'تونة'])->assertOk()->json('items.0');
        $this->assertNotContains($this->p['catTuna']->id, [...$this->ids($tuna['matches']), ...$this->ids($tuna['alternatives'])]);

        $cat = $this->postJson($this->url(), ['text' => 'أكل قطط تونة'])->assertOk()->json('items.0');
        $this->assertSame($this->p['catTuna']->id, $cat['matches'][0]['item']['id']);
    }

    public function test_a_brand_word_alone_finds_the_brands_products(): void
    {
        config(['services.openai.key' => null]);

        $this->postJson($this->url(), ['text' => 'اندومي'])->assertOk()
            ->assertJsonPath('items.0.status', 'matched')
            ->assertJsonPath('items.0.matches.0.item.id', $this->p['indomie']->id)
            ->assertJsonPath('items.0.matches.0.confidence', 'high');
    }

    public function test_a_variant_number_is_strict_and_a_flavour_is_not_the_product(): void
    {
        config(['services.openai.key' => null]);

        $diapers = $this->postJson($this->url(), ['text' => 'حفاضات بامبرز مقاس 4'])->assertOk()->json('items.0');
        $this->assertSame([$this->p['diaper4']->id], $this->ids($diapers['matches']));
        $this->assertSame('high', $diapers['matches'][0]['confidence']);
        $this->assertSame($this->p['diaper5']->id, $diapers['alternatives'][0]['item']['id']);
        $this->assertSame('size', $diapers['alternatives'][0]['reason']);

        $apple = $this->postJson($this->url(), ['text' => 'تفاح أحمر'])->assertOk()->json('items.0');
        $this->assertSame($this->p['apple']->id, $apple['matches'][0]['item']['id']);
        $this->assertNotContains($this->p['appleDrink']->id, $this->ids($apple['matches']), 'an apple-flavoured drink is not an apple');
    }

    public function test_large_and_small_pick_the_biggest_and_smallest_pack(): void
    {
        config(['services.openai.key' => null]);

        $big = $this->postJson($this->url(), ['text' => 'أبي حليب المراعي الكبير'])->assertOk()->json('items.0');
        $this->assertSame($this->p['milk2']->id, $big['matches'][0]['item']['id']);
        $this->assertSame('high', $big['matches'][0]['confidence']);
        $this->assertContains($this->p['milk1']->id, $this->ids($big['alternatives']));

        $small = $this->postJson($this->url(), ['text' => 'حليب المراعي الصغير'])->assertOk()->json('items.0');
        $this->assertSame($this->p['milk1']->id, $small['matches'][0]['item']['id']);

        $dozen = $this->postJson($this->url(), ['text' => 'دزينة بيض'])->assertOk()->json('items.0');
        $this->assertSame('12 pcs', $dozen['request']['size']);
        $this->assertSame(1, $dozen['request']['quantity']);
    }

    public function test_horizontal_lists_with_glued_or_missing_conjunctions_are_split(): void
    {
        config(['services.openai.key' => null]);

        // "و" glued to the next word.
        $glued = $this->postJson($this->url(), ['text' => 'بيبسي وشطه'])->assertOk()->json('items');
        $this->assertCount(2, $glued);
        $this->assertSame($this->p['pepsi']->id, $glued[0]['matches'][0]['item']['id']);
        $this->assertSame($this->p['hotSauce']->id, $glued[1]['matches'][0]['item']['id']);

        // Spaces around the و.
        $this->assertCount(2, $this->postJson($this->url(), ['text' => 'بيبسي و شطه'])->assertOk()->json('items'));

        // No punctuation at all: fall back to one product per word when the whole phrase finds nothing.
        $bare = $this->postJson($this->url(), ['text' => 'بيبسي شطه موز'])->assertOk()->json('items');
        $this->assertCount(3, $bare);
        $this->assertSame([$this->p['pepsi']->id, $this->p['hotSauce']->id, $this->p['banana']->id], array_map(fn ($r) => $r['matches'][0]['item']['id'], $bare));

        // …but a real multi-word product is never torn apart.
        $toast = $this->postJson($this->url(), ['text' => 'خبز توست'])->assertOk()->json('items');
        $this->assertCount(1, $toast);
        $this->assertSame($this->p['toast']->id, $toast[0]['matches'][0]['item']['id']);

        // A product that starts with و keeps its name.
        $waffle = $this->postJson($this->url(), ['text' => 'بسكويت وافل، حليب'])->assertOk()->json('items');
        $this->assertCount(2, $waffle);
        $this->assertSame($this->p['waffle']->id, $waffle[0]['matches'][0]['item']['id']);
    }

    public function test_a_barcode_in_the_list_hits_the_exact_product(): void
    {
        $this->fakeAi([$this->ai('6281007011112', null, null, 1, null, [])]);

        $this->postJson($this->url(), ['text' => '6281007011112'])->assertOk()
            ->assertJsonPath('items.0.matches.0.item.id', $this->p['milk2']->id)
            ->assertJsonPath('items.0.matches.0.confidence', 'high');
    }

    // -- fallbacks ------------------------------------------------------------

    public function test_without_an_api_key_the_heuristic_parser_still_answers(): void
    {
        config(['services.openai.key' => null]);
        Http::fake();

        $text = "حليب المراعي 2 لتر\n3 علب تونة\nكيلوين طماطم\nأي نوع زيت زيتون\nكرتونين موية\nبيض 30 حبة";
        $res = $this->postJson($this->url(), ['text' => $text])->assertOk();

        Http::assertNothingSent();
        $this->assertSame('heuristic', $res->json('source'));
        $this->assertNotNull($res->json('notice'));
        $items = $res->json('items');
        $this->assertCount(6, $items);

        $this->assertSame($this->p['milk2']->id, $items[0]['matches'][0]['item']['id']);
        $this->assertSame('2 l', $items[0]['request']['size']);
        $this->assertSame(3, $items[1]['request']['quantity']);
        $this->assertSame('can', $items[1]['request']['unit']);
        $this->assertSame($this->p['tunaRio']->id, $items[1]['matches'][0]['item']['id']);
        $this->assertSame(2, $items[2]['request']['quantity']);
        $this->assertSame('kg', $items[2]['request']['unit']);
        $this->assertSame($this->p['tomato']->id, $items[2]['matches'][0]['item']['id']);
        $this->assertSame($this->p['olive']->id, $items[3]['matches'][0]['item']['id']);
        $this->assertSame('high', $items[3]['matches'][0]['confidence']);
        $this->assertSame(2, $items[4]['request']['quantity']);
        $this->assertSame('carton', $items[4]['request']['unit']);
        $this->assertSame($this->p['water']->id, $items[4]['matches'][0]['item']['id'], '"موية" finds "مياه"');
        $this->assertSame($this->p['eggs']->id, $items[5]['matches'][0]['item']['id']);
    }

    public function test_english_list_works_in_heuristic_mode(): void
    {
        config(['services.openai.key' => null]);

        $res = $this->postJson($this->url(), ['text' => '2 cartons of water, almarai milk 2 l, 30 eggs, three cans tuna'])->assertOk();
        $items = $res->json('items');

        $this->assertSame($this->p['water']->id, $items[0]['matches'][0]['item']['id']);
        $this->assertSame(2, $items[0]['request']['quantity']);
        $this->assertSame($this->p['milk2']->id, $items[1]['matches'][0]['item']['id']);
        $this->assertSame('high', $items[1]['matches'][0]['confidence']);
        $this->assertSame($this->p['eggs']->id, $items[2]['matches'][0]['item']['id']);
        $this->assertSame(3, $items[3]['request']['quantity']);
    }

    public function test_model_failure_falls_back_to_heuristic_and_is_logged(): void
    {
        Http::fake(['api.openai.com/*' => Http::response(['error' => ['message' => 'overloaded']], 500)]);

        $res = $this->postJson($this->url(), ['text' => 'حليب المراعي، موز'])->assertOk();

        $this->assertSame('heuristic', $res->json('source'));
        $this->assertNotNull($res->json('notice'));
        $this->assertSame($this->p['banana']->id, $res->json('items.1.matches.0.item.id'));
        $this->assertSame('failed', AiUsageLog::query()->value('status'));
    }

    public function test_model_timeout_falls_back_to_heuristic(): void
    {
        Http::fake(fn () => throw new ConnectionException('cURL error 28: timed out'));

        $res = $this->postJson($this->url(), ['text' => 'موز'])->assertOk();

        $this->assertSame('heuristic', $res->json('source'));
        $this->assertSame('timeout', AiUsageLog::query()->value('status'));
    }

    public function test_unusable_model_answer_falls_back(): void
    {
        Http::fake(['api.openai.com/*' => Http::response(['choices' => [['message' => ['content' => 'not json']]]])]);

        $this->postJson($this->url(), ['text' => 'موز'])->assertOk()->assertJsonPath('source', 'heuristic');
    }

    // -- limits and validation -----------------------------------------------

    public function test_validation_of_the_text(): void
    {
        Http::fake();
        $this->postJson($this->url(), ['text' => ''])->assertStatus(422)->assertJsonPath('error_code', 'VALIDATION_FAILED');
        $this->postJson($this->url(), [])->assertStatus(422);
        $this->postJson($this->url(), ['text' => str_repeat('حليب ', 500)])->assertStatus(422);
        $this->postJson($this->url(), ['text' => ['x']])->assertStatus(422);
        Http::assertNothingSent();
    }

    public function test_an_unrecognisable_list_is_a_clear_error(): void
    {
        $this->fakeAi([]);
        $this->postJson($this->url(), ['text' => '؟؟؟ ...'])->assertStatus(422)->assertJsonPath('error_code', 'SMART_LIST_EMPTY');
    }

    public function test_more_than_fifty_items_is_rejected_and_fifty_is_fine(): void
    {
        // Http::fake keeps the first stub for a URL, so answer by request text.
        Http::fake(['api.openai.com/*' => function (ClientRequest $req) {
            $n = str_contains($req->data()['messages'][1]['content'], 'خمسين') ? 50 : 51;
            $items = array_map(fn ($i) => $this->ai($i % 2 ? 'موز' : 'بيض', null, null, 1, null, []), range(1, $n));

            return Http::response(['choices' => [['message' => ['content' => json_encode(['items' => $items], JSON_UNESCAPED_UNICODE)]]], 'usage' => []]);
        }]);

        $this->postJson($this->url(), ['text' => 'قائمة طويلة جداً'])->assertStatus(422)->assertJsonPath('error_code', 'SMART_LIST_TOO_LONG');
        $this->postJson($this->url(), ['text' => 'قائمة من خمسين منتجاً'])->assertOk()->assertJsonPath('summary.total', 50);
    }

    public function test_only_supermarkets_and_known_stores(): void
    {
        Http::fake();
        $this->postJson('/api/v1/stores/NOPE1234/smart-list', ['text' => 'موز'])->assertNotFound()->assertJsonPath('error_code', 'STORE_NOT_FOUND');

        $this->store->forceFill(['business_type' => 'restaurant'])->save();
        $this->postJson($this->url(), ['text' => 'موز'])->assertStatus(422)->assertJsonPath('error_code', 'SMART_LIST_UNAVAILABLE');
        Http::assertNothingSent();
    }

    public function test_rate_limited_per_ip(): void
    {
        config(['services.openai.key' => null]);
        for ($i = 0; $i < 6; $i++) {
            $this->postJson($this->url(), ['text' => "موز $i"])->assertOk();
        }
        $this->postJson($this->url(), ['text' => 'موز 7'])->assertStatus(429)->assertJsonPath('error_code', 'TOO_MANY_REQUESTS');
    }

    /**
     * Products are found through `search_text`, which the model fills on save.
     * Rows written around Eloquent (bulk imports) are invisible to the list
     * until `menu:search-index` indexes them — and a renamed product is
     * re-indexed on its own.
     */
    public function test_products_are_found_through_their_search_text(): void
    {
        $this->fakeAi([$this->ai('زبادي', null, null, 1, 'piece', ['yogurt'])]);
        $this->assertSame('unmatched', $this->postJson($this->url(), ['text' => 'زبادي'])->assertOk()->json('items.0.status'));

        DB::table('menu_items')->insert([
            'store_id' => $this->store->id, 'merchant_id' => $this->store->merchant_id, 'name_ar' => 'زبادي نادك',
            'price' => 3, 'is_active' => 1, 'is_available' => 1, 'created_at' => now(), 'updated_at' => now(),
        ]);
        $this->assertSame('unmatched', $this->postJson($this->url(), ['text' => 'زبادي'])->assertOk()->json('items.0.status'));

        $this->artisan('menu:search-index')->assertSuccessful();
        $this->assertSame(' زبادي نادك ', MenuItem::withoutGlobalScopes()->where('name_ar', 'زبادي نادك')->value('search_text'));
        $this->assertSame('matched', $this->postJson($this->url(), ['text' => 'زبادي'])->assertOk()->json('items.0.status'));

        // Renaming re-indexes through the model.
        app(TenantContext::class)->setTenant(Merchant::query()->find($this->store->merchant_id));
        $this->p['banana']->update(['name_ar' => 'لبن رائب']);
        app(TenantContext::class)->setTenant(null);
        // (normalised: ئ → ي)
        $this->assertSame(' لبن رايب banana 1 كجم ', $this->p['banana']->fresh()->search_text);
    }

    public function test_matches_and_alternatives_are_capped_and_deduplicated(): void
    {
        app(TenantContext::class)->setTenant(Merchant::query()->find($this->store->merchant_id));
        foreach (range(1, 8) as $i) {
            MenuItem::create(['store_id' => $this->store->id, 'name_ar' => "موز $i", 'price' => $i]);
        }
        app(TenantContext::class)->setTenant(null);
        $this->fakeAi([$this->ai('موز', null, null, 1, 'kg', ['banana'])]);

        $matches = $this->postJson($this->url(), ['text' => 'موز'])->assertOk()->json('items.0.matches');

        $this->assertCount(6, $matches);
        $this->assertSame(6, count(array_unique($this->ids($matches))));
    }
}
