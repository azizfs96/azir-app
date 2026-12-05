<?php

namespace Tests\Feature;

use App\Models\Branch;
use App\Models\BranchSchedule;
use App\Models\MenuCategory;
use App\Models\MenuItem;
use App\Models\Merchant;
use App\Models\Store;
use App\Models\User;
use App\Support\TenantContext;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Tests\TestCase;

/**
 * GET /stores/nearby — the stores map: published, operational stores with a
 * branch inside the radius, nearest first, with open/closed and distance.
 */
class NearbyStoresTest extends TestCase
{
    use RefreshDatabase;

    private function store(string $name, float $lat, float $lng, string $type = 'supermarket', bool $published = true, string $status = 'approved'): Store
    {
        $merchant = Merchant::factory()->create(['status' => $status]);
        User::factory()->create(['merchant_id' => $merchant->id, 'role' => 'merchant_owner']);
        app(TenantContext::class)->setTenant($merchant);
        $store = Store::factory()->create([
            'merchant_id' => $merchant->id, 'name_ar' => $name, 'name_en' => $name, 'business_type' => $type,
            'is_published' => $published, 'timezone' => 'Asia/Riyadh',
        ]);
        $branch = Branch::factory()->create(['merchant_id' => $merchant->id, 'store_id' => $store->id, 'latitude' => $lat, 'longitude' => $lng]);
        foreach (range(0, 6) as $day) {
            BranchSchedule::create(['branch_id' => $branch->id, 'day_of_week' => $day, 'opens_at' => '00:00', 'closes_at' => '23:59', 'is_closed' => false]);
        }
        app(TenantContext::class)->setTenant(null);
        $this->app->forgetInstance(TenantContext::class);

        return $store;
    }

    public function test_lists_reachable_stores_inside_the_radius_nearest_first(): void
    {
        // Al Malqa, Riyadh.
        $near = $this->store('سوق الملقا', 24.8100, 46.6100);
        $farther = $this->store('مخبز الياسمين', 24.8300, 46.6300, 'restaurant');
        $this->store('بعيد جداً', 24.4000, 46.9000);                       // ~50 km
        $this->store('غير منشور', 24.8110, 46.6110, published: false);
        $this->store('تاجر موقوف', 24.8120, 46.6120, status: 'suspended');

        $res = $this->getJson('/api/v1/stores/nearby?lat=24.8090&lng=46.6090&radius_km=5')->assertOk();

        $this->assertSame(['سوق الملقا', 'مخبز الياسمين'], $res->json('data.*.name'));
        $this->assertSame(2, $res->json('meta.total'));
        $first = $res->json('data.0');
        $this->assertSame($near->public_token, $first['token']);
        $this->assertSame('supermarket', $first['type']);
        $this->assertTrue($first['is_open']);
        $this->assertSame('11:59 PM', $first['closes_at']); // the test suite runs in English
        $this->assertEqualsWithDelta(0.15, $first['distance_km'], 0.1);
        $this->assertEqualsWithDelta(24.81, $first['branch']['latitude'], 0.001);
        $this->assertSame($farther->public_token, $res->json('data.1.token'));
        $this->assertNull($first['opens_at'], 'open now → no next opening time');
        $this->assertNull($first['discount_percent']);
        $this->assertSame([], $first['featured']);
    }

    public function test_card_extras_deepest_discount_and_top_picks(): void
    {
        $store = $this->store('سوق', 24.8100, 46.6100);
        app(TenantContext::class)->setTenant(Merchant::query()->find($store->merchant_id));
        $cat = MenuCategory::create(['store_id' => $store->id, 'name_ar' => 'بقالة']);
        $mk = fn (array $a) => MenuItem::create($a + ['store_id' => $store->id, 'menu_category_id' => $cat->id, 'price' => 10]);
        $mk(['name_ar' => 'حليب', 'is_featured' => true, 'price' => 8, 'compare_at_price' => 10]);     // 20%
        $mk(['name_ar' => 'أرز', 'compare_at_price' => 20]);                                            // 50%, not featured
        foreach (range(1, 5) as $i) {
            $mk(['name_ar' => "مميز $i", 'is_featured' => true]);
        }
        $mk(['name_ar' => 'مخفي', 'is_featured' => true, 'is_active' => false, 'compare_at_price' => 100]);
        app(TenantContext::class)->setTenant(null);
        $this->app->forgetInstance(TenantContext::class);

        $first = $this->getJson('/api/v1/stores/nearby?lat=24.8090&lng=46.6090')->assertOk()->json('data.0');

        $this->assertSame(50, $first['discount_percent'], 'the deepest live discount, inactive products ignored');
        $this->assertCount(5, $first['featured'], 'capped top picks (six are featured)');
        $this->assertSame('حليب', $first['featured'][0]['name']);
        $this->assertEquals(8, $first['featured'][0]['price']);
    }

    public function test_filters_by_business_type_and_validates_input(): void
    {
        $this->store('سوق', 24.8100, 46.6100);
        $this->store('مطعم', 24.8105, 46.6105, 'restaurant');

        $this->getJson('/api/v1/stores/nearby?lat=24.8090&lng=46.6090&type=restaurant')
            ->assertOk()->assertJsonCount(1, 'data')->assertJsonPath('data.0.name', 'مطعم');

        $this->getJson('/api/v1/stores/nearby?lat=24.8090')->assertStatus(422);
        $this->getJson('/api/v1/stores/nearby?lat=24.8090&lng=46.6090&radius_km=500')->assertStatus(422);
        $this->getJson('/api/v1/stores/nearby?lat=24.8090&lng=46.6090&type=bank')->assertStatus(422);
    }

    public function test_a_store_code_called_nearby_is_still_not_a_store(): void
    {
        $this->getJson('/api/v1/stores/nearby')->assertStatus(422);
    }
}
