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
 * `branches:near` — plant a branch of every published store around one point.
 *
 * A tester in a city with no branches sees an empty map, which is correct but
 * useless. This gives them something to look at without touching the stores
 * themselves, and the map must then actually return all of them.
 */
class AddBranchNearCommandTest extends TestCase
{
    use RefreshDatabase;

    /** Riyadh store with one branch, open 08:00–22:00 except Friday. */
    private function store(string $name, bool $published = true): Store
    {
        $merchant = Merchant::factory()->create(['status' => 'approved']);
        User::factory()->create(['merchant_id' => $merchant->id, 'role' => 'merchant_owner']);
        app(TenantContext::class)->setTenant($merchant);
        $store = Store::factory()->create([
            'merchant_id' => $merchant->id, 'name_ar' => $name, 'name_en' => $name,
            'business_type' => 'supermarket', 'is_published' => $published, 'timezone' => 'Asia/Riyadh',
        ]);
        $branch = Branch::factory()->create([
            'merchant_id' => $merchant->id, 'store_id' => $store->id,
            'city' => 'الرياض', 'latitude' => 24.8100, 'longitude' => 46.6100,
        ]);
        foreach (range(0, 6) as $day) {
            BranchSchedule::create([
                'branch_id' => $branch->id, 'day_of_week' => $day,
                'opens_at' => '08:00', 'closes_at' => '22:00', 'is_closed' => $day === 5,
            ]);
        }
        app(TenantContext::class)->setTenant(null);
        $this->app->forgetInstance(TenantContext::class);

        return $store;
    }

    public function test_every_published_store_gets_a_branch_the_map_can_find(): void
    {
        $a = $this->store('سوق البركة');
        $b = $this->store('برجر بلد');
        $this->store('غير منشور', published: false);

        // Jeddah, where the tester is.
        $this->artisan('branches:near', ['lat' => 21.6008307, 'lng' => 39.1670443, '--city' => 'جدة'])
            ->assertSuccessful();

        $branches = Branch::withoutGlobalScopes()->where('city', 'جدة')->get();
        $this->assertCount(2, $branches, 'one each, and nothing for the unpublished store');

        foreach ($branches as $branch) {
            $this->assertTrue($branch->is_active);
            $this->assertStringEndsWith('جدة', $branch->name_ar);
            // Within a few hundred metres of the point, not on top of it.
            $this->assertEqualsWithDelta(21.6008307, (float) $branch->latitude, 0.01);
            $this->assertEqualsWithDelta(39.1670443, (float) $branch->longitude, 0.01);
            // Hours copied from the store's own branch, Friday closure included.
            $hours = BranchSchedule::where('branch_id', $branch->id)->orderBy('day_of_week')->get();
            $this->assertCount(7, $hours);
            $this->assertSame('08:00:00', (string) $hours[0]->opens_at);
            $this->assertTrue((bool) $hours[5]->is_closed);
        }

        // Two pins, not one: the fan-out keeps them apart.
        $this->assertNotSame(
            (string) $branches[0]->latitude.(string) $branches[0]->longitude,
            (string) $branches[1]->latitude.(string) $branches[1]->longitude,
        );

        // What the tester's app will ask for.
        $names = $this->getJson('/api/v1/stores/nearby?lat=21.6008307&lng=39.1670443&radius_km=8')
            ->assertOk()->json('data.*.name');
        $this->assertEqualsCanonicalizing(['سوق البركة', 'برجر بلد'], $names);

        // The Riyadh branches are untouched, so that map still works.
        $this->assertSame(
            ['سوق البركة', 'برجر بلد'],
            $this->getJson('/api/v1/stores/nearby?lat=24.8090&lng=46.6090&radius_km=5')->json('data.*.name'),
        );
        // All three Riyadh branches, the unpublished store's included.
        $this->assertSame(3, Branch::withoutGlobalScopes()->where('city', 'الرياض')->count());
        unset($a, $b);
    }

    public function test_running_it_again_moves_the_same_branch(): void
    {
        $this->store('سوق البركة');

        $this->artisan('branches:near', ['lat' => 21.6008307, 'lng' => 39.1670443, '--city' => 'جدة']);
        $first = Branch::withoutGlobalScopes()->where('city', 'جدة')->sole();

        $this->artisan('branches:near', ['lat' => 21.5000, 'lng' => 39.2000, '--city' => 'جدة'])
            ->assertSuccessful();

        $again = Branch::withoutGlobalScopes()->where('city', 'جدة')->sole();
        $this->assertSame($first->id, $again->id, 'the branch moved, a second one was not created');
        $this->assertEqualsWithDelta(21.5, (float) $again->latitude, 0.01);
        $this->assertCount(7, BranchSchedule::where('branch_id', $again->id)->get(), 'hours were not duplicated');
    }

    public function test_one_store_can_be_singled_out_and_a_dry_run_writes_nothing(): void
    {
        $only = $this->store('سوق البركة');
        $this->store('برجر بلد');

        $this->artisan('branches:near', [
            'lat' => 21.6008307, 'lng' => 39.1670443, '--city' => 'جدة',
            '--token' => [$only->public_token], '--dry-run' => true,
        ])->assertSuccessful();
        $this->assertSame(0, Branch::withoutGlobalScopes()->where('city', 'جدة')->count());

        $this->artisan('branches:near', [
            'lat' => 21.6008307, 'lng' => 39.1670443, '--city' => 'جدة',
            '--token' => [$only->public_token],
        ])->assertSuccessful();

        $branch = Branch::withoutGlobalScopes()->where('city', 'جدة')->sole();
        $this->assertSame($only->id, $branch->store_id);
    }

    public function test_a_nonsense_coordinate_is_refused(): void
    {
        $this->store('سوق البركة');

        $this->artisan('branches:near', ['lat' => 120, 'lng' => 39.0])->assertFailed();
        $this->assertSame(0, Branch::withoutGlobalScopes()->where('city', 'جدة')->count());
    }
}
