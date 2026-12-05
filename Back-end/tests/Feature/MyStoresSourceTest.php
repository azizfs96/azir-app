<?php

namespace Tests\Feature;

use App\Models\Branch;
use App\Models\Merchant;
use App\Models\Store;
use App\Models\User;
use App\Support\TenantContext;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Tests\TestCase;

/**
 * POST /me/stores — where an added store came from.
 *
 * The stores map is a browse surface: entering a store from it must not add
 * it (the app sends `from=map` and skips the call). The card's own button is
 * the deliberate add, and it records `map` so the merchant can tell those
 * customers from the ones who scanned a code.
 */
class MyStoresSourceTest extends TestCase
{
    use RefreshDatabase;

    private function store(string $name = 'سوق الملقا'): Store
    {
        $merchant = Merchant::factory()->create(['status' => 'approved']);
        User::factory()->create(['merchant_id' => $merchant->id, 'role' => 'merchant_owner']);
        app(TenantContext::class)->setTenant($merchant);
        $store = Store::factory()->create([
            'merchant_id' => $merchant->id, 'name_ar' => $name, 'name_en' => $name,
            'business_type' => 'supermarket', 'is_published' => true, 'timezone' => 'Asia/Riyadh',
        ]);
        Branch::factory()->create(['merchant_id' => $merchant->id, 'store_id' => $store->id]);
        app(TenantContext::class)->setTenant(null);
        $this->app->forgetInstance(TenantContext::class);

        return $store;
    }

    private function signIn(string $phone = '0512345678'): string
    {
        $this->app['auth']->forgetGuards();
        $this->postJson('/api/v1/auth/otp/request', ['phone' => $phone]);

        return $this->postJson('/api/v1/auth/otp/verify', [
            'phone' => $phone, 'code' => '1111', 'first_name' => 'Abdulaziz',
        ])->json('token');
    }

    public function test_a_store_added_from_the_map_is_recorded_as_such(): void
    {
        $store = $this->store();
        $token = $this->signIn();

        $this->withToken($token)
            ->postJson('/api/v1/me/stores', ['token' => $store->public_token, 'added_via' => 'map'])
            ->assertCreated()
            ->assertJsonPath('newly_added', true);

        $this->assertDatabaseHas('customer_stores', [
            'store_id' => $store->id,
            'added_via' => 'map',
        ]);

        // It is now in the customer's list, which is the whole point.
        $this->assertSame(
            [$store->public_token],
            $this->withToken($token)->getJson('/api/v1/me/stores')->assertOk()->json('data.*.token'),
        );
    }

    public function test_an_unknown_source_is_rejected(): void
    {
        $store = $this->store();
        $token = $this->signIn();

        $this->withToken($token)
            ->postJson('/api/v1/me/stores', ['token' => $store->public_token, 'added_via' => 'guesswork'])
            ->assertStatus(422);

        $this->assertDatabaseCount('customer_stores', 0);
    }

    public function test_a_guest_cannot_add_a_store(): void
    {
        $store = $this->store();

        $this->postJson('/api/v1/me/stores', ['token' => $store->public_token, 'added_via' => 'map'])
            ->assertUnauthorized();

        $this->assertDatabaseCount('customer_stores', 0);
    }
}
