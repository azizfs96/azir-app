<?php

namespace App\Http\Controllers\Api\V1\Merchant;

use App\Engines\BusinessEngineRegistry;
use App\Http\Resources\CatalogProductResource;
use App\Http\Resources\MenuItemResource;
use App\Models\CatalogCategory;
use App\Models\CatalogProduct;
use App\Models\MenuCategory;
use App\Models\MenuItem;
use App\Models\Store;
use App\Support\TenantContext;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\DB;
use Illuminate\Validation\Rule;
use Symfony\Component\HttpKernel\Exception\NotFoundHttpException;

/**
 * The shared product library as a supermarket merchant sees it: browse and
 * search it, then copy chosen products into the store with a price.
 *
 * Only supermarket stores get these endpoints (a restaurant has no business
 * picking from a grocery library) — the engine, not the client, decides.
 * Writes go through the same MenuItem model, tenant scope and validation
 * rules as hand-typed products, so nothing downstream can tell the difference.
 */
class CatalogLibraryController extends MerchantController
{
    public function __construct(TenantContext $tenant, private readonly BusinessEngineRegistry $engines)
    {
        parent::__construct($tenant);
    }

    private function supermarketStore(): Store
    {
        $store = $this->merchantStore();
        if ($this->engines->for($store)->key() !== 'supermarket') {
            throw new NotFoundHttpException();
        }

        return $store;
    }

    /** GET /merchant/catalog/library?q=&category_id=&page= — paginated, with the store's copies flagged. */
    public function index(Request $request): JsonResponse
    {
        $store = $this->supermarketStore();
        $data = $request->validate([
            'q' => ['sometimes', 'nullable', 'string', 'max:80'],
            'category_id' => ['sometimes', 'nullable', 'integer', 'exists:catalog_categories,id'],
            'page' => ['sometimes', 'integer', 'min:1', 'max:5000'],
            'per_page' => ['sometimes', 'integer', 'min:1', 'max:60'],
        ]);

        $page = CatalogProduct::query()
            ->where('is_active', true)
            ->when($data['category_id'] ?? null, fn ($q, $id) => $q->where('catalog_category_id', $id))
            ->when($data['q'] ?? null, fn ($q, $term) => $q->search($term))
            ->with('category')
            ->orderBy('name_ar')
            ->orderBy('id')
            ->simplePaginate((int) ($data['per_page'] ?? 36));

        // One query for "already in my store": live copies of just this page's ids.
        $ids = collect($page->items())->pluck('id');
        $owned = $ids->isEmpty() ? collect() : MenuItem::query()
            ->where('store_id', $store->id)
            ->whereIn('catalog_product_id', $ids)
            ->pluck('id', 'catalog_product_id');
        foreach ($page->items() as $product) {
            $product->menu_item_id = $owned[$product->id] ?? null;
        }

        return response()->json([
            'data' => CatalogProductResource::collection($page->items()),
            'meta' => [
                'current_page' => $page->currentPage(),
                'per_page' => $page->perPage(),
                'has_more' => $page->hasMorePages(),
            ],
        ]);
    }

    /** GET /merchant/catalog/library/categories — with product counts (cached briefly). */
    public function categories(): JsonResponse
    {
        $this->supermarketStore();
        $rows = Cache::remember('catalog.categories.v1', now()->addMinutes(10), fn () => CatalogCategory::query()
            ->withCount(['products' => fn ($q) => $q->where('is_active', true)])
            ->having('products_count', '>', 0)
            ->orderBy('sort_order')
            ->orderBy('name_ar')
            ->get()
            ->map(fn (CatalogCategory $c) => [
                'id' => $c->id, 'name_ar' => $c->name_ar, 'name_en' => $c->name_en, 'count' => $c->products_count,
            ])
            ->all());

        return response()->json(['data' => $rows, 'total' => CatalogProduct::query()->where('is_active', true)->count()]);
    }

    /**
     * POST /merchant/catalog/library/add — copy up to 50 products into the
     * store. Each gets the merchant's price (compare-at, stock, featured
     * optional) and lands in the store category matching the library category
     * (created on first use) unless a store category is given explicitly.
     * Products already in the store are reported as skipped, not duplicated.
     */
    public function add(Request $request): JsonResponse
    {
        $store = $this->supermarketStore();
        $data = $request->validate([
            'items' => ['required', 'array', 'min:1', 'max:50'],
            'items.*.catalog_product_id' => ['required', 'integer', 'distinct', Rule::exists('catalog_products', 'id')->where('is_active', true)],
            'items.*.price' => ['required', 'numeric', 'min:0', 'max:99999.99'],
            'items.*.compare_at_price' => ['sometimes', 'nullable', 'numeric', 'min:0', 'max:99999.99'],
            'items.*.stock_quantity' => ['sometimes', 'nullable', 'integer', 'min:0', 'max:1000000'],
            'items.*.is_featured' => ['sometimes', 'boolean'],
            'items.*.menu_category_id' => [
                'sometimes', 'nullable', 'integer',
                Rule::exists('menu_categories', 'id')->where('store_id', $store->id),
            ],
        ]);

        foreach ($data['items'] as $i => $row) {
            $was = $row['compare_at_price'] ?? null;
            if ($was !== null && (float) $was <= (float) $row['price']) {
                return response()->json([
                    'error_code' => 'VALIDATION_ERROR',
                    'message' => __('merchant.compare_at_must_exceed_price'),
                    'errors' => ["items.$i.compare_at_price" => [__('merchant.compare_at_must_exceed_price')]],
                ], 422);
            }
        }

        $products = CatalogProduct::query()->with('category')
            ->whereIn('id', collect($data['items'])->pluck('catalog_product_id'))
            ->get()->keyBy('id');
        $existing = MenuItem::query()
            ->where('store_id', $store->id)
            ->whereIn('catalog_product_id', $products->keys())
            ->pluck('id', 'catalog_product_id');
        $nextSort = (int) MenuItem::query()->where('store_id', $store->id)->max('sort_order') + 1;

        $created = [];
        $skipped = [];
        DB::transaction(function () use ($data, $products, $existing, $store, &$nextSort, &$created, &$skipped): void {
            $storeCategories = [];
            foreach ($data['items'] as $row) {
                $product = $products[$row['catalog_product_id']];
                if (isset($existing[$product->id])) {
                    $skipped[] = ['catalog_product_id' => $product->id, 'menu_item_id' => $existing[$product->id]];
                    continue;
                }
                $categoryId = $row['menu_category_id'] ?? null;
                if ($categoryId === null && $product->category !== null) {
                    $key = $product->category->name_ar;
                    $categoryId = $storeCategories[$key] ??= $this->storeCategoryFor($store, $product->category)->id;
                }
                $created[] = MenuItem::create([
                    'store_id' => $store->id,
                    'menu_category_id' => $categoryId,
                    'catalog_product_id' => $product->id,
                    'name_ar' => $product->name_ar,
                    'name_en' => $product->name_en,
                    'price' => $row['price'],
                    'compare_at_price' => $row['compare_at_price'] ?? null,
                    'unit' => $product->unit,
                    'stock_quantity' => $row['stock_quantity'] ?? null,
                    // The library photo lives on object storage; clients accept absolute URLs.
                    'image_path' => $product->image_url,
                    'is_featured' => (bool) ($row['is_featured'] ?? false),
                    'is_available' => true,
                    'is_active' => true,
                    'sort_order' => $nextSort++,
                ]);
            }
        });

        return response()->json([
            'data' => MenuItemResource::collection($created),
            'skipped' => $skipped,
        ], 201);
    }

    /** The store's own category that mirrors a library category, created on first use. */
    private function storeCategoryFor(Store $store, CatalogCategory $category): MenuCategory
    {
        $found = MenuCategory::query()->where('store_id', $store->id)->where('name_ar', $category->name_ar)->first();
        if ($found) {
            return $found;
        }
        $sort = (int) MenuCategory::query()->where('store_id', $store->id)->max('sort_order') + 1;

        return MenuCategory::create([
            'store_id' => $store->id,
            'catalog_category_id' => $category->id,
            'name_ar' => $category->name_ar,
            'name_en' => $category->name_en,
            'sort_order' => $sort,
        ]);
    }
}
