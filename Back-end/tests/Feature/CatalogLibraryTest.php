<?php

namespace Tests\Feature;

use App\Models\CatalogCategory;
use App\Models\CatalogProduct;
use App\Models\MenuCategory;
use App\Models\MenuItem;
use App\Models\Merchant;
use App\Models\Store;
use App\Models\User;
use App\Support\TenantContext;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\Cache;
use Tests\TestCase;

/**
 * The shared product library: supermarket merchants browse a platform-wide
 * list of products (with photos on object storage) and copy the ones they
 * stock into their own menu with their own price.
 */
class CatalogLibraryTest extends TestCase
{
    use RefreshDatabase;

    private Merchant $merchant;

    private Store $store;

    private User $owner;

    private CatalogCategory $dairy;

    private CatalogProduct $milk;

    private CatalogProduct $laban;

    protected function setUp(): void
    {
        parent::setUp();
        Cache::flush();

        $this->merchant = Merchant::factory()->create(['status' => 'approved']);
        $this->store = Store::factory()->create(['merchant_id' => $this->merchant->id, 'business_type' => 'supermarket']);
        $this->owner = User::factory()->create(['role' => 'merchant_owner', 'merchant_id' => $this->merchant->id]);

        $this->dairy = CatalogCategory::findOrCreateByName('الألبان', 'Dairy');
        $this->milk = CatalogProduct::create([
            'external_id' => 'A1', 'barcode' => '6281000000011', 'name_ar' => 'حليب المراعي كامل الدسم', 'name_en' => 'Almarai Full Fat Milk',
            'brand' => 'المراعي', 'catalog_category_id' => $this->dairy->id, 'unit' => '1 لتر',
            'image_url' => 'https://cdn.example.com/p/a1.jpg', 'suggested_price' => 6.5,
        ]);
        $this->laban = CatalogProduct::create([
            'external_id' => 'A2', 'name_ar' => 'لبن نادك', 'brand' => 'نادك',
            'catalog_category_id' => $this->dairy->id, 'unit' => '2 لتر', 'image_url' => 'https://cdn.example.com/p/a2.jpg',
        ]);
        CatalogProduct::create(['external_id' => 'A3', 'name_ar' => 'منتج موقوف', 'is_active' => false]);
    }

    private function asOwner()
    {
        return $this->actingAs($this->owner);
    }

    // -- browsing --------------------------------------------------------------

    public function test_merchant_lists_library_with_in_store_flag(): void
    {
        app(TenantContext::class)->setTenant($this->merchant);
        $copy = MenuItem::create([
            'store_id' => $this->store->id, 'catalog_product_id' => $this->milk->id,
            'name_ar' => 'حليب', 'price' => 7,
        ]);
        app(TenantContext::class)->setTenant(null);

        $res = $this->asOwner()->getJson('/api/v1/merchant/catalog/library')->assertOk();

        $rows = collect($res->json('data'))->keyBy('id');
        $this->assertCount(2, $rows, 'inactive products are hidden');
        $this->assertSame($copy->id, $rows[$this->milk->id]['menu_item_id']);
        $this->assertNull($rows[$this->laban->id]['menu_item_id']);
        $this->assertSame('https://cdn.example.com/p/a1.jpg', $rows[$this->milk->id]['image']);
        $this->assertSame('الألبان', $rows[$this->milk->id]['category']['name_ar']);
        $this->assertFalse($res->json('meta.has_more'));
    }

    public function test_search_matches_name_brand_and_barcode(): void
    {
        $this->asOwner()->getJson('/api/v1/merchant/catalog/library?q='.urlencode('نادك'))->assertOk()
            ->assertJsonCount(1, 'data')->assertJsonPath('data.0.id', $this->laban->id);
        $this->asOwner()->getJson('/api/v1/merchant/catalog/library?q=Almarai')->assertOk()
            ->assertJsonPath('data.0.id', $this->milk->id);
        $this->asOwner()->getJson('/api/v1/merchant/catalog/library?q=6281000000011')->assertOk()
            ->assertJsonCount(1, 'data')->assertJsonPath('data.0.id', $this->milk->id);
        $this->asOwner()->getJson('/api/v1/merchant/catalog/library?q=%25')->assertOk()->assertJsonCount(0, 'data');
    }

    public function test_categories_carry_active_counts(): void
    {
        $this->asOwner()->getJson('/api/v1/merchant/catalog/library/categories')->assertOk()
            ->assertJsonPath('total', 2)
            ->assertJsonPath('data.0.name_ar', 'الألبان')
            ->assertJsonPath('data.0.count', 2);
    }

    // -- adding to the store ---------------------------------------------------

    public function test_adding_copies_products_into_store_with_merchant_price(): void
    {
        $res = $this->asOwner()->postJson('/api/v1/merchant/catalog/library/add', [
            'items' => [
                ['catalog_product_id' => $this->milk->id, 'price' => 7.25, 'compare_at_price' => 8.5, 'stock_quantity' => 40, 'is_featured' => true],
                ['catalog_product_id' => $this->laban->id, 'price' => 11],
            ],
        ])->assertCreated();

        $this->assertCount(2, $res->json('data'));
        $this->assertSame([], $res->json('skipped'));

        $item = MenuItem::query()->where('catalog_product_id', $this->milk->id)->first();
        $this->assertNotNull($item);
        $this->assertSame($this->store->id, $item->store_id);
        $this->assertSame($this->merchant->id, $item->merchant_id, 'tenant scope fills merchant_id');
        $this->assertSame('حليب المراعي كامل الدسم', $item->name_ar);
        $this->assertSame('1 لتر', $item->unit);
        $this->assertSame('https://cdn.example.com/p/a1.jpg', $item->image_path);
        $this->assertEquals(7.25, (float) $item->price);
        $this->assertEquals(8.5, (float) $item->compare_at_price);
        $this->assertSame(40, $item->stock_quantity);
        $this->assertTrue($item->is_featured);
        $this->assertTrue($item->is_available);

        // A matching store category was created once and reused for both products.
        $cats = MenuCategory::query()->where('store_id', $this->store->id)->get();
        $this->assertCount(1, $cats);
        $this->assertSame('الألبان', $cats[0]->name_ar);
        $this->assertSame($cats[0]->id, MenuItem::query()->where('catalog_product_id', $this->laban->id)->value('menu_category_id'));

        // The storefront shows it like any hand-typed product.
        app(TenantContext::class)->setTenant(null);
        $this->app->forgetInstance(TenantContext::class);
        $json = $this->getJson("/api/v1/stores/{$this->store->public_token}")->assertOk()->json();
        $shown = collect($json['menu']['categories'])->flatMap(fn ($c) => $c['items'])->firstWhere('name_ar', 'حليب المراعي كامل الدسم');
        $this->assertNotNull($shown);
        $this->assertSame('https://cdn.example.com/p/a1.jpg', $shown['image']);
    }

    public function test_long_library_names_and_urls_copy_without_truncation(): void
    {
        $name = str_repeat('شامبو سائل للأبنية السوداء ', 7); // ~190 chars, longer than the old 120 limit
        $url = 'https://cdn.example.com/'.str_repeat('a', 300).'.jpg';
        $long = CatalogProduct::create(['external_id' => 'L1', 'name_ar' => $name, 'image_url' => $url]);

        $this->asOwner()->postJson('/api/v1/merchant/catalog/library/add', [
            'items' => [['catalog_product_id' => $long->id, 'price' => 40.54]],
        ])->assertCreated();

        $item = MenuItem::query()->where('catalog_product_id', $long->id)->firstOrFail();
        $this->assertSame($name, $item->name_ar);
        $this->assertSame($url, $item->image_path);
    }

    public function test_adding_again_is_skipped_not_duplicated(): void
    {
        $body = ['items' => [['catalog_product_id' => $this->milk->id, 'price' => 7]]];
        $this->asOwner()->postJson('/api/v1/merchant/catalog/library/add', $body)->assertCreated();
        $res = $this->asOwner()->postJson('/api/v1/merchant/catalog/library/add', $body)->assertCreated();

        $this->assertCount(0, $res->json('data'));
        $this->assertSame($this->milk->id, $res->json('skipped.0.catalog_product_id'));
        $this->assertSame(1, MenuItem::query()->where('catalog_product_id', $this->milk->id)->count());
    }

    public function test_explicit_store_category_is_used_and_must_belong_to_store(): void
    {
        app(TenantContext::class)->setTenant($this->merchant);
        $mine = MenuCategory::create(['store_id' => $this->store->id, 'name_ar' => 'عروض']);
        app(TenantContext::class)->setTenant(null);

        $other = Merchant::factory()->create(['status' => 'approved']);
        app(TenantContext::class)->setTenant($other);
        $otherStore = Store::factory()->create(['merchant_id' => $other->id, 'business_type' => 'supermarket']);
        $theirs = MenuCategory::create(['store_id' => $otherStore->id, 'name_ar' => 'غريب']);
        app(TenantContext::class)->setTenant(null);

        $this->asOwner()->postJson('/api/v1/merchant/catalog/library/add', [
            'items' => [['catalog_product_id' => $this->milk->id, 'price' => 7, 'menu_category_id' => $theirs->id]],
        ])->assertStatus(422);

        $this->asOwner()->postJson('/api/v1/merchant/catalog/library/add', [
            'items' => [['catalog_product_id' => $this->milk->id, 'price' => 7, 'menu_category_id' => $mine->id]],
        ])->assertCreated();
        $this->assertSame($mine->id, MenuItem::query()->where('catalog_product_id', $this->milk->id)->value('menu_category_id'));
    }

    public function test_validation_rejects_bad_prices_inactive_products_and_big_batches(): void
    {
        $this->asOwner()->postJson('/api/v1/merchant/catalog/library/add', [
            'items' => [['catalog_product_id' => $this->milk->id, 'price' => 9, 'compare_at_price' => 9]],
        ])->assertStatus(422)->assertJsonPath('error_code', 'VALIDATION_ERROR');

        $inactive = CatalogProduct::query()->where('external_id', 'A3')->first();
        $this->asOwner()->postJson('/api/v1/merchant/catalog/library/add', [
            'items' => [['catalog_product_id' => $inactive->id, 'price' => 9]],
        ])->assertStatus(422);

        $this->asOwner()->postJson('/api/v1/merchant/catalog/library/add', [
            'items' => [['catalog_product_id' => $this->milk->id]],
        ])->assertStatus(422);

        $items = array_map(fn ($i) => ['catalog_product_id' => $this->milk->id, 'price' => 1], range(1, 51));
        $this->asOwner()->postJson('/api/v1/merchant/catalog/library/add', ['items' => $items])->assertStatus(422);
    }

    // -- gating ----------------------------------------------------------------

    public function test_library_is_not_available_to_non_supermarket_stores(): void
    {
        $this->store->forceFill(['business_type' => 'restaurant'])->save();

        $this->asOwner()->getJson('/api/v1/merchant/catalog/library')->assertNotFound();
        $this->asOwner()->getJson('/api/v1/merchant/catalog/library/categories')->assertNotFound();
        $this->asOwner()->postJson('/api/v1/merchant/catalog/library/add', [
            'items' => [['catalog_product_id' => $this->milk->id, 'price' => 7]],
        ])->assertNotFound();
        $this->assertSame(0, MenuItem::query()->count());
    }

    public function test_library_requires_a_merchant_login(): void
    {
        $this->getJson('/api/v1/merchant/catalog/library')->assertUnauthorized();

        $customer = User::factory()->create(['role' => 'customer']);
        $this->actingAs($customer)->getJson('/api/v1/merchant/catalog/library')->assertForbidden();
    }

    // -- import command --------------------------------------------------------

    public function test_import_command_upserts_from_csv_with_auto_mapped_columns(): void
    {
        $path = sys_get_temp_dir().'/catalog_'.uniqid().'.csv';
        file_put_contents($path, "\xEF\xBB\xBFsku,Product Name,Brand,Category,Size,Image,Price\n".
            "P1,شاي ليبتون,ليبتون,مشروبات,100 كيس,products/p1.jpg,12.50\n".
            "P2,أرز أبو كاس,أبو كاس,أرز,5 كجم,https://cdn.example.com/p2.jpg,\n".
            ",بدون معرف,,,,,\n".
            "P1,شاي ليبتون أصفر,ليبتون,مشروبات,100 كيس,products/p1.jpg,13\n");

        $this->artisan('catalog:import', ['path' => $path, '--base-url' => 'https://cdn.example.com/'])->assertSuccessful();

        $p1 = CatalogProduct::query()->where('external_id', 'P1')->first();
        $this->assertNotNull($p1);
        $this->assertSame('شاي ليبتون أصفر', $p1->name_ar, 'later row with the same id wins');
        $this->assertSame('https://cdn.example.com/products/p1.jpg', $p1->image_url);
        $this->assertEquals(13.0, (float) $p1->suggested_price);
        $this->assertSame('مشروبات', $p1->category->name_ar);
        $this->assertSame('100 كيس', $p1->unit);

        $p2 = CatalogProduct::query()->where('external_id', 'P2')->first();
        $this->assertSame('https://cdn.example.com/p2.jpg', $p2->image_url);
        $this->assertNull($p2->suggested_price);

        // The row without an id gets a stable one from its name, so it imports too.
        $this->assertSame(3 + 3, CatalogProduct::query()->count());

        // Re-running does not duplicate.
        $this->artisan('catalog:import', ['path' => $path])->assertSuccessful();
        $this->assertSame(3 + 3, CatalogProduct::query()->count());
        unlink($path);
    }

    public function test_import_command_reads_json_and_deactivates_missing(): void
    {
        $path = sys_get_temp_dir().'/catalog_'.uniqid().'.json';
        file_put_contents($path, json_encode(['products' => [
            ['id' => 'A1', 'name' => 'حليب المراعي', 'image_url' => 'https://cdn.example.com/p/a1-new.jpg', 'category' => 'الألبان'],
        ]], JSON_UNESCAPED_UNICODE));

        $this->artisan('catalog:import', ['path' => $path, '--deactivate-missing' => true])->assertSuccessful();

        $this->assertSame('https://cdn.example.com/p/a1-new.jpg', $this->milk->fresh()->image_url);
        $this->assertTrue($this->milk->fresh()->is_active);
        $this->assertFalse($this->laban->fresh()->is_active);
        $this->assertSame(1, CatalogCategory::query()->where('name_ar', 'الألبان')->count(), 'category reused, not duplicated');
        unlink($path);
    }
}
