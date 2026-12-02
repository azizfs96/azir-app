<?php

namespace Tests\Feature;

use App\Domain\Catalog\CatalogTaxonomy;
use App\Models\Branch;
use App\Models\CatalogCategory;
use App\Models\MenuCategory;
use App\Models\MenuItem;
use App\Models\Merchant;
use App\Models\Store;
use App\Models\User;
use App\Support\TenantContext;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Tests\TestCase;

/**
 * The paged product endpoint behind every supermarket grid, and the
 * storefront summary (categories with counts, design groups, photos) it
 * pairs with.
 */
class StoreItemsTest extends TestCase
{
    use RefreshDatabase;

    private Store $store;

    private MenuCategory $dairy;

    private MenuCategory $drinks;

    protected function setUp(): void
    {
        parent::setUp();

        $merchant = Merchant::factory()->create(['status' => 'approved']);
        User::factory()->create(['merchant_id' => $merchant->id, 'role' => 'merchant_owner']);
        app(TenantContext::class)->setTenant($merchant);

        $this->store = Store::factory()->create([
            'merchant_id' => $merchant->id, 'business_type' => 'supermarket', 'is_published' => true,
        ]);
        Branch::factory()->create(['merchant_id' => $merchant->id, 'store_id' => $this->store->id]);

        $libraryDairy = CatalogCategory::create(['name_ar' => 'الحليب واللبن', 'name_en' => 'Milk & Laban', 'slug' => 'milk-laban']);
        $libraryDrinks = CatalogCategory::create(['name_ar' => 'العصائر', 'name_en' => 'Juices', 'slug' => 'juices']);
        $this->artisan('catalog:taxonomy', ['--no-photos' => true])->assertSuccessful();

        $this->dairy = MenuCategory::create(['store_id' => $this->store->id, 'catalog_category_id' => $libraryDairy->id, 'name_ar' => 'الحليب واللبن', 'sort_order' => 1]);
        $this->drinks = MenuCategory::create(['store_id' => $this->store->id, 'catalog_category_id' => $libraryDrinks->id, 'name_ar' => 'العصائر', 'sort_order' => 2]);

        $rows = [
            ['حليب طازج', $this->dairy, 6.5, 8.0, true],
            ['لبن', $this->dairy, 4.0, null, false],
            ['زبادي', $this->dairy, 3.0, 3.5, false],
            ['عصير برتقال', $this->drinks, 9.0, null, true],
            ['عصير تفاح', $this->drinks, 7.0, 10.0, false],
        ];
        foreach ($rows as $i => [$name, $category, $price, $was, $featured]) {
            MenuItem::create([
                'store_id' => $this->store->id, 'menu_category_id' => $category->id, 'name_ar' => $name,
                'price' => $price, 'compare_at_price' => $was, 'is_featured' => $featured,
                'is_available' => true, 'is_active' => true, 'sort_order' => $i,
            ]);
        }

        app(TenantContext::class)->setTenant(null);
        $this->app->forgetInstance(TenantContext::class);
    }

    public function test_the_storefront_summarises_a_supermarket_instead_of_listing_every_product(): void
    {
        $json = $this->getJson("/api/v1/stores/{$this->store->public_token}")->assertOk()->json('menu');

        $this->assertSame(5, $json['item_count']);
        $this->assertSame([3, 2], array_column($json['categories'], 'item_count'));
        $this->assertArrayNotHasKey('items', $json['categories'][0]);
        $this->assertSame([], $json['uncategorised']);

        // Library-mirrored categories fold into the design's groups with photos.
        $this->assertSame('dairy_cheese', $json['categories'][0]['group']['key']);
        $this->assertSame('ألبان وأجبان', $json['categories'][0]['group']['name_ar']);
        $this->assertSame('Dairy & Cheese', $json['categories'][0]['group']['name_en']);
        $this->assertStringEndsWith('catalog/subcategories/milk_laban.jpg', $json['categories'][0]['photo']);
        $this->assertSame(['dairy_cheese', 'beverages'], array_column($json['groups'], 'key'));
        $this->assertSame(3, $json['groups'][0]['item_count']);
        $this->assertStringEndsWith('catalog/groups/dairy_cheese.jpg', $json['groups'][0]['photo']);

        // Home strips: deepest deal first, newest featured first.
        $this->assertSame(['عصير تفاح', 'حليب طازج', 'زبادي'], array_column($json['deals'], 'name'));
        $this->assertCount(2, $json['featured']);
    }

    public function test_products_page_by_category_group_search_deals_and_featured(): void
    {
        $base = "/api/v1/stores/{$this->store->public_token}/items";

        $byCategory = $this->getJson("$base?category_id={$this->dairy->id}&per_page=2")->assertOk()->json();
        $this->assertSame(3, $byCategory['meta']['total']);
        $this->assertTrue($byCategory['meta']['has_more']);
        $this->assertCount(2, $byCategory['data']);
        $this->assertSame('حليب طازج', $byCategory['data'][0]['name'], 'featured first in best-selling order');

        $page2 = $this->getJson("$base?category_id={$this->dairy->id}&per_page=2&page=2")->assertOk()->json();
        $this->assertCount(1, $page2['data']);
        $this->assertFalse($page2['meta']['has_more']);

        $byGroup = $this->getJson("$base?group=beverages")->assertOk()->json();
        $this->assertSame(['عصير برتقال', 'عصير تفاح'], array_column($byGroup['data'], 'name'));

        $search = $this->getJson("$base?q=".urlencode('عصير')."&sort=price_asc")->assertOk()->json();
        $this->assertSame(['عصير تفاح', 'عصير برتقال'], array_column($search['data'], 'name'));

        $deals = $this->getJson("$base?deals=1")->assertOk()->json();
        $this->assertSame(['عصير تفاح', 'حليب طازج', 'زبادي'], array_column($deals['data'], 'name'));

        $featured = $this->getJson("$base?featured=1")->assertOk()->json();
        $this->assertCount(2, $featured['data']);

        $ids = MenuItem::withoutTenancy()->where('store_id', $this->store->id)->whereIn('name_ar', ['لبن', 'زبادي'])->pluck('id');
        $byIds = $this->getJson("$base?ids={$ids->implode(',')}")->assertOk()->json();
        $this->assertEqualsCanonicalizing(['لبن', 'زبادي'], array_column($byIds['data'], 'name'));

        $this->getJson("$base?group=nope")->assertStatus(422);
        $this->getJson('/api/v1/stores/NOPE1234/items')->assertStatus(404);
    }

    public function test_the_taxonomy_covers_every_design_subcategory_once(): void
    {
        $seen = [];
        foreach (CatalogTaxonomy::SUBCATEGORIES as $photo => [$group, , , $names]) {
            $this->assertArrayHasKey($group, CatalogTaxonomy::GROUPS, "$photo points at an unknown group");
            foreach ($names as $name) {
                $this->assertArrayNotHasKey($name, $seen, "library category '$name' is listed twice");
                $seen[$name] = $photo;
                $this->assertSame($photo, CatalogTaxonomy::photoKeyFor($name));
            }
        }
        $this->assertCount(81, CatalogTaxonomy::SUBCATEGORIES);
        $this->assertNull(CatalogTaxonomy::photoKeyFor('Not a category'));
    }
}
