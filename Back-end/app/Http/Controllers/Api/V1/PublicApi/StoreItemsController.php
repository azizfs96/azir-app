<?php

namespace App\Http\Controllers\Api\V1\PublicApi;

use App\Domain\Catalog\CatalogTaxonomy;
use App\Domain\Discovery\StoreResolver;
use App\Http\Controllers\Controller;
use App\Http\Resources\MenuItemResource;
use App\Models\MenuCategory;
use App\Models\MenuItem;
use Illuminate\Database\Eloquent\Builder;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Validation\Rule;

/**
 * GET /stores/{token}/items — a page of a supermarket's products.
 *
 * A supermarket carries tens of thousands of products, so the storefront
 * payload lists only the categories (with counts) and a few featured / deal
 * products; every grid in the app pages through this endpoint instead:
 * by category, by design group, by search term, the deals, the best sellers,
 * or an explicit id list (cart recovery, reorder).
 */
class StoreItemsController extends Controller
{
    public const MAX_PER_PAGE = 60;

    public function __construct(private readonly StoreResolver $resolver) {}

    public function __invoke(string $token, Request $request): JsonResponse
    {
        $store = $this->resolver->resolve($token);
        if ($store === null) {
            return response()->json(['message' => __('errors.invalid_store_code'), 'error_code' => 'STORE_NOT_FOUND'], 404);
        }

        $data = $request->validate([
            'category_id' => ['sometimes', 'integer'],
            'group' => ['sometimes', 'string', Rule::in(array_keys(CatalogTaxonomy::GROUPS))],
            'q' => ['sometimes', 'string', 'max:80'],
            'deals' => ['sometimes', 'boolean'],
            'featured' => ['sometimes', 'boolean'],
            'ids' => ['sometimes', 'string', 'max:2000'],
            'sort' => ['sometimes', Rule::in(['best_selling', 'price_asc', 'price_desc', 'discount'])],
            'page' => ['sometimes', 'integer', 'min:1'],
            'per_page' => ['sometimes', 'integer', 'min:1', 'max:'.self::MAX_PER_PAGE],
        ]);

        $query = MenuItem::query()
            ->where('store_id', $store->id)
            ->where('is_active', true)
            ->with(['optionGroups.options' => fn ($q) => $q->where('is_available', true), 'catalogProduct']);

        if (isset($data['category_id'])) {
            $query->where('menu_category_id', (int) $data['category_id']);
        }
        if (isset($data['group'])) {
            $categoryIds = MenuCategory::query()->where('store_id', $store->id)
                ->whereHas('catalogCategory', fn (Builder $q) => $q->where('group_key', $data['group']))
                ->pluck('id');
            $query->whereIn('menu_category_id', $categoryIds);
        }
        if (! empty($data['q'])) {
            $term = '%'.str_replace(['%', '_'], ['\%', '\_'], trim($data['q'])).'%';
            $query->where(fn (Builder $q) => $q->where('name_ar', 'like', $term)->orWhere('name_en', 'like', $term));
        }
        if (! empty($data['deals'])) {
            $query->whereNotNull('compare_at_price')->whereColumn('compare_at_price', '>', 'price');
        }
        if (! empty($data['featured'])) {
            $query->where('is_featured', true);
        }
        if (! empty($data['ids'])) {
            $ids = array_values(array_filter(array_map('intval', explode(',', $data['ids']))));
            $query->whereIn('id', array_slice($ids, 0, 200));
        }

        $sort = $data['sort'] ?? (! empty($data['deals']) ? 'discount' : (! empty($data['featured']) ? 'featured_at' : 'best_selling'));
        match ($sort) {
            'price_asc' => $query->orderBy('price')->orderBy('id'),
            'price_desc' => $query->orderByDesc('price')->orderBy('id'),
            'discount' => $query->orderByRaw('(compare_at_price - price) / compare_at_price DESC')->orderBy('id'),
            'featured_at' => $query->orderByDesc('featured_at')->orderBy('sort_order')->orderBy('id'),
            default => $query->orderByDesc('is_featured')->orderBy('sort_order')->orderBy('id'),
        };

        $perPage = (int) ($data['per_page'] ?? 30);
        $page = $query->paginate($perPage, ['*'], 'page', (int) ($data['page'] ?? 1));

        return response()->json([
            'data' => MenuItemResource::collection($page->items())->resolve($request),
            'meta' => [
                'total' => $page->total(),
                'page' => $page->currentPage(),
                'per_page' => $perPage,
                'has_more' => $page->hasMorePages(),
            ],
        ]);
    }
}
