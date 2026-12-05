<?php

namespace App\Console\Commands;

use App\Models\Branch;
use App\Models\BranchSchedule;
use App\Models\Store;
use App\Support\TenantContext;
use Illuminate\Console\Command;
use Illuminate\Support\Facades\DB;

/**
 * Gives every published store a branch around one point, so a tester standing
 * there sees all of them on the stores map.
 *
 * The map asks the server for stores within a radius of the customer, so a
 * tester in another city sees nothing at all — not a bug, just no branch near
 * them. This command plants one: the branches are fanned out around the point
 * (a few hundred metres apart) so their pins do not land on top of each other,
 * and each copies its store's existing opening hours so "open until …" stays
 * truthful. Idempotent: re-running moves the same branch instead of adding a
 * second one.
 *
 *   php artisan branches:near 21.6008307 39.1670443 --city=جدة
 */
class AddBranchNear extends Command
{
    protected $signature = 'branches:near
        {lat : Latitude of the point to gather the stores around}
        {lng : Longitude of the point}
        {--city= : City name for the branch (also used in its name)}
        {--address= : Street/address line for the branch}
        {--spread=400 : How far from the point to place them, in metres}
        {--token=* : Only these store tokens (default: every published store)}
        {--dry-run : Show what would change and write nothing}';

    protected $description = 'Add (or move) one branch per published store around a point, for testing the stores map';

    public function handle(): int
    {
        $lat = (float) $this->argument('lat');
        $lng = (float) $this->argument('lng');
        $city = $this->option('city') ?: 'جدة';
        $spread = max(0.0, (float) $this->option('spread'));
        $dry = (bool) $this->option('dry-run');
        $only = array_filter((array) $this->option('token'));

        if (abs($lat) > 90 || abs($lng) > 180) {
            $this->error('That is not a coordinate.');

            return self::FAILURE;
        }

        $stores = Store::query()
            ->published()
            ->when($only !== [], fn ($q) => $q->whereIn('public_token', array_map('strtoupper', $only)))
            ->with('merchant')
            ->orderBy('id')
            ->get();

        if ($stores->isEmpty()) {
            $this->error('No published stores to give a branch to.');

            return self::FAILURE;
        }

        $this->line(sprintf('%d store(s) around %.6f, %.6f (%s):', $stores->count(), $lat, $lng, $city));

        foreach ($stores as $i => $store) {
            // Fan them out evenly on a circle: no two pins in the same place.
            [$bLat, $bLng] = self::offset($lat, $lng, $spread, 2 * M_PI * $i / max(1, $stores->count()));
            $name = $store->name_ar.' — '.$city;

            // Branches are tenant-scoped; act as the store's own merchant.
            app(TenantContext::class)->setTenant($store->merchant);
            try {
                $existing = Branch::query()->where('store_id', $store->id)->where('city', $city)->first();
                $hours = $this->hoursOf($store);

                $this->line(sprintf(
                    '  %s %s → %.6f, %.6f  (%s)',
                    $existing === null ? '+' : '~',
                    $store->public_token,
                    $bLat,
                    $bLng,
                    $existing === null ? 'new branch' : "moves branch {$existing->id}",
                ));

                if ($dry) {
                    continue;
                }

                DB::transaction(function () use ($store, $existing, $name, $city, $bLat, $bLng, $hours) {
                    $branch = $existing ?? new Branch(['store_id' => $store->id]);
                    $branch->fill([
                        'store_id' => $store->id,
                        'name_ar' => $name,
                        'name_en' => ($store->name_en ?: $store->name_ar).' — '.$city,
                        'city' => $city,
                        'address_line' => $this->option('address') ?: null,
                        'latitude' => round($bLat, 8),
                        'longitude' => round($bLng, 8),
                        'is_active' => true,
                    ]);
                    $branch->merchant_id = $store->merchant_id;
                    $branch->save();

                    // Opening hours copied from the store's first branch, so
                    // the card's "open until" is the same as the real one.
                    BranchSchedule::query()->where('branch_id', $branch->id)->delete();
                    foreach ($hours as $row) {
                        BranchSchedule::create($row + ['branch_id' => $branch->id]);
                    }
                });
            } finally {
                app(TenantContext::class)->setTenant(null);
                $this->laravel->forgetInstance(TenantContext::class);
            }
        }

        $this->newLine();
        $this->info($dry ? 'Dry run: nothing was written.' : 'Done. The map shows them within its radius of that point.');

        return self::SUCCESS;
    }

    /**
     * The hours to give the new branch: whatever the store's existing branch
     * keeps, or all day when it has none.
     *
     * @return list<array{day_of_week:int,opens_at:string,closes_at:string,is_closed:bool}>
     */
    private function hoursOf(Store $store): array
    {
        $source = Branch::query()
            ->where('store_id', $store->id)
            ->whereNotNull('latitude')
            ->orderBy('id')
            ->first();

        $rows = $source === null ? [] : $source->schedules()->orderBy('day_of_week')->get()
            ->map(fn (BranchSchedule $s) => [
                'day_of_week' => $s->day_of_week,
                'opens_at' => $s->opens_at,
                'closes_at' => $s->closes_at,
                'is_closed' => (bool) $s->is_closed,
            ])->all();

        if ($rows !== []) {
            return $rows;
        }

        return array_map(fn (int $day) => [
            'day_of_week' => $day,
            'opens_at' => '00:00',
            'closes_at' => '23:59',
            'is_closed' => false,
        ], range(0, 6));
    }

    /** A point `metres` away from (lat,lng) on the given bearing. */
    private static function offset(float $lat, float $lng, float $metres, float $bearing): array
    {
        $dLat = ($metres * cos($bearing)) / 111_320.0;
        $dLng = ($metres * sin($bearing)) / (111_320.0 * max(cos(deg2rad($lat)), 0.05));

        return [$lat + $dLat, $lng + $dLng];
    }
}
