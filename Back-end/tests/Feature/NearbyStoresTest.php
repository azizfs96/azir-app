<?php

namespace Tests\Feature;

use App\Models\Branch;
use App\Models\BranchSchedule;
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
