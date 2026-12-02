<?php

namespace App\Models;

use App\Domain\Concerns\BelongsToTenant;
use App\Domain\SmartList\ShoppingListMatcher;
use Illuminate\Database\Eloquent\Attributes\Fillable;
use Illuminate\Database\Eloquent\Factories\HasFactory;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;
use Illuminate\Database\Eloquent\Relations\HasMany;
use Illuminate\Database\Eloquent\SoftDeletes;

/**
 * One orderable dish (RestaurantEngine).
 *
 * `is_active` is menu curation (does it belong on the menu at all);
 * `is_available` is the live sold-out switch flipped during service.
 * A customer can order it only when BOTH are true — the distinction exists so
 * that "sold out tonight" never means "re-enter the whole dish tomorrow".
 */
#[Fillable([
    'store_id', 'menu_category_id', 'name_ar', 'name_en', 'description_ar',
    'description_en', 'price', 'compare_at_price', 'unit', 'stock_quantity', 'calories', 'image_path', 'catalog_product_id',
    'is_available', 'is_featured', 'is_active', 'sort_order',
])]
class MenuItem extends Model
{
    use BelongsToTenant, HasFactory, SoftDeletes;

    protected function casts(): array
    {
        return [
            'price' => 'decimal:2',
            'compare_at_price' => 'decimal:2',
            'stock_quantity' => 'integer',
            'calories' => 'integer',
            'is_available' => 'boolean',
            'is_active' => 'boolean',
            'is_featured' => 'boolean',
            'featured_at' => 'datetime',
            'sort_order' => 'integer',
        ];
    }

    protected static function booted(): void
    {
        // Stamp the moment a product becomes featured, so the storefront can
        // show the merchant's latest picks first; clear it when un-featured.
        static::saving(function (MenuItem $item): void {
            if ($item->isDirty('is_featured')) {
                $item->featured_at = $item->is_featured ? now() : null;
            }
            // Keep the smart-list search tokens in step with the name / brand / size.
            if ($item->search_text === null || $item->isDirty(['name_ar', 'name_en', 'unit', 'catalog_product_id'])) {
                $item->search_text = $item->buildSearchText();
            }
        });
    }

    /**
     * The normalised words of the name, brand, unit and barcode, as the smart
     * shopping list searches them (see ShoppingListMatcher::searchText).
     */
    public function buildSearchText(): string
    {
        $product = null;
        if ($this->catalog_product_id !== null) {
            $product = $this->relationLoaded('catalogProduct') && ! $this->isDirty('catalog_product_id')
                ? $this->catalogProduct
                : CatalogProduct::query()->select(['id', 'brand', 'barcode'])->find($this->catalog_product_id);
        }

        return ShoppingListMatcher::searchText($this->name_ar, $this->name_en, $product?->brand, $this->unit, $product?->barcode);
    }

    public function store(): BelongsTo
    {
        return $this->belongsTo(Store::class);
    }

    public function category(): BelongsTo
    {
        return $this->belongsTo(MenuCategory::class, 'menu_category_id');
    }

    /** The shared-library product this was copied from, if any (brand, barcode). */
    public function catalogProduct(): BelongsTo
    {
        return $this->belongsTo(CatalogProduct::class);
    }

    public function optionGroups(): HasMany
    {
        return $this->hasMany(MenuOptionGroup::class)->orderBy('sort_order')->orderBy('id');
    }

    /** A tracked product at zero is sold out; untracked (null) never is. */
    public function inStock(): bool
    {
        return $this->stock_quantity === null || $this->stock_quantity > 0;
    }

    /** Whole-percent saving from the compare-at price, or null without one. */
    public function discountPercent(): ?int
    {
        $was = (float) ($this->compare_at_price ?? 0);
        $now = (float) $this->price;
        if ($was <= 0 || $was <= $now) {
            return null;
        }

        return (int) round(($was - $now) / $was * 100);
    }

    public function isOrderable(): bool
    {
        return $this->is_active && $this->is_available && $this->deleted_at === null;
    }

    public function displayName(string $locale = 'ar'): string
    {
        return $locale === 'en' ? ($this->name_en ?: $this->name_ar) : $this->name_ar;
    }
}
