<?php

namespace App\Http\Controllers\Api\V1\PublicApi;

use App\Domain\Merchant\OpeningHoursSummary;
use App\Http\Controllers\Controller;
use App\Models\MenuItem;
use App\Models\Store;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;

/**
 * GET /stores/nearby?lat&lng&radius_km&type — the stores map ("خريطة الحي").
 *
 * The published, operational stores that have a branch with coordinates
 * inside the radius, nearest first, with what the map's pin and store card
 * show: type, logo, brand colour, open/closed and today's closing time, the
 * store's preparation time, and the nearest branch's position.
 *
 * Added on the owner's request (2026-12-04) as the map screen's only data
 * source; the catalogue, prices and ordering still go through the store's
 * own endpoints. This is a browse surface, not a search: no free text.
 */
class NearbyStoresController extends Controller
{
    public const DEFAULT_RADIUS_KM = 5.0;

    public const MAX_RADIUS_KM = 30.0;

    public const LIMIT = 80;

    /** Top picks shown on the selected store's card. */
    public const TOP_PRODUCTS = 4;

    public function __invoke(Request $request): JsonResponse
    {
        $data = $request->validate([
            'lat' => ['required', 'numeric', 'between:-90,90'],
            'lng' => ['required', 'numeric', 'between:-180,180'],
            'radius_km' => ['sometimes', 'numeric', 'min:0.2', 'max:'.self::MAX_RADIUS_KM],
            'type' => ['sometimes', 'string', 'in:'.implode(',', array_keys(config('wasla.engines')))],
        ]);
        $lat = (float) $data['lat'];
        $lng = (float) $data['lng'];
        $radius = (float) ($data['radius_km'] ?? self::DEFAULT_RADIUS_KM);
        $locale = app()->getLocale();

        // A bounding box narrows the SQL; the exact distance is computed below.
        $dLat = $radius / 111.0;
        $dLng = $radius / (111.0 * max(cos(deg2rad($lat)), 0.05));

        $stores = Store::query()
            ->published()
            ->when(isset($data['type']), fn ($q) => $q->where('business_type', $data['type']))
            ->whereHas('branches', fn ($q) => $q
                ->where('is_active', true)
                ->whereBetween('latitude', [$lat - $dLat, $lat + $dLat])
                ->whereBetween('longitude', [$lng - $dLng, $lng + $dLng]))
            ->with(['merchant', 'activeBranches.schedules', 'bookingSettings'])
            ->get()
            ->filter(fn (Store $store) => $store->isReachable());

        // Per-store extras for the card: the deepest live discount and the
        // merchant's top picks — two grouped queries, not one per store.
        $storeIds = $stores->pluck('id')->all();
        $discounts = [];
        $featured = [];
        if ($storeIds !== []) {
            $products = MenuItem::query()
                ->whereIn('store_id', $storeIds)
                ->where('is_active', true)->where('is_available', true)
                ->where(fn ($q) => $q->where('is_featured', true)->orWhereNotNull('compare_at_price'))
                ->orderByDesc('is_featured')->orderByDesc('featured_at')->orderBy('sort_order')
                ->get(['id', 'store_id', 'name_ar', 'name_en', 'price', 'compare_at_price', 'image_path', 'is_featured', 'featured_at', 'sort_order', 'stock_quantity']);
            foreach ($products as $p) {
                $pct = $p->discountPercent();
                if ($pct !== null && $pct > ($discounts[$p->store_id] ?? 0)) {
                    $discounts[$p->store_id] = $pct;
                }
                if ($p->is_featured && count($featured[$p->store_id] ?? []) < self::TOP_PRODUCTS) {
                    $featured[$p->store_id][] = [
                        'id' => $p->id,
                        'name' => $p->displayName($locale),
                        'price' => (float) $p->price,
                        'image' => $p->image_path,
                        'in_stock' => $p->inStock(),
                    ];
                }
            }
        }

        $rows = [];
        foreach ($stores as $store) {
            $nearest = null;
            $best = INF;
            foreach ($store->activeBranches as $branch) {
                if ($branch->latitude === null || $branch->longitude === null) {
                    continue;
                }
                $km = self::haversineKm($lat, $lng, (float) $branch->latitude, (float) $branch->longitude);
                if ($km < $best) {
                    $best = $km;
                    $nearest = $branch;
                }
            }
            if ($nearest === null || $best > $radius) {
                continue;
            }
            $rows[] = [
                'token' => $store->public_token,
                'name' => $store->displayName($locale),
                'type' => $store->business_type,
                'logo' => $store->logo_path,
                'brand_color' => $store->brand_color,
                'is_open' => OpeningHoursSummary::isBranchOpenNow($nearest, $store->timezone),
                'closes_at' => OpeningHoursSummary::closesAt($nearest, $locale, $store->timezone),
                'opens_at' => OpeningHoursSummary::opensAt($nearest, $locale, $store->timezone),
                'prep_minutes' => $store->bookingSettings?->default_prep_minutes,
                'delivery_fee' => $store->bookingSettings?->delivery_fee !== null ? (float) $store->bookingSettings->delivery_fee : null,
                'min_order' => $store->bookingSettings?->delivery_min_order !== null ? (float) $store->bookingSettings->delivery_min_order : null,
                'discount_percent' => $discounts[$store->id] ?? null,
                'featured' => $featured[$store->id] ?? [],
                'distance_km' => round($best, 1),
                'branch' => [
                    'id' => $nearest->id,
                    'name' => $nearest->displayName($locale),
                    'latitude' => (float) $nearest->latitude,
                    'longitude' => (float) $nearest->longitude,
                ],
            ];
        }
        usort($rows, fn ($a, $b) => $a['distance_km'] <=> $b['distance_km']);

        return response()->json([
            'data' => array_slice($rows, 0, self::LIMIT),
            'meta' => ['total' => count($rows), 'radius_km' => $radius],
        ]);
    }

    /** Great-circle distance in kilometres. */
    public static function haversineKm(float $lat1, float $lng1, float $lat2, float $lng2): float
    {
        $r = 6371.0;
        $dLat = deg2rad($lat2 - $lat1);
        $dLng = deg2rad($lng2 - $lng1);
        $a = sin($dLat / 2) ** 2 + cos(deg2rad($lat1)) * cos(deg2rad($lat2)) * sin($dLng / 2) ** 2;

        return 2 * $r * asin(min(1.0, sqrt($a)));
    }
}
