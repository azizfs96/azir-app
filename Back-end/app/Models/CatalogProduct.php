<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Builder;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;

/**
 * One product of the shared library (see the catalog migration). Merchants
 * never edit these; they copy one into their own menu_items with a price.
 */
class CatalogProduct extends Model
{
    protected $fillable = [
        'external_id', 'barcode', 'name_ar', 'name_en', 'brand', 'catalog_category_id',
        'unit', 'image_url', 'suggested_price', 'is_active',
    ];

    protected function casts(): array
    {
        return [
            'suggested_price' => 'decimal:2',
            'is_active' => 'bool',
        ];
    }

    public function category(): BelongsTo
    {
        return $this->belongsTo(CatalogCategory::class, 'catalog_category_id');
    }

    /**
     * Name / brand / barcode search. The library is tens of thousands of rows,
     * small enough for indexed prefix + contains matching to answer in
     * milliseconds; an exact barcode hits its index directly.
     */
    public function scopeSearch(Builder $query, string $term): Builder
    {
        $term = trim($term);
        if ($term === '') {
            return $query;
        }
        if (preg_match('/^\d{6,}$/', $term)) {
            return $query->where('barcode', $term);
        }
        $like = '%'.str_replace(['%', '_'], ['\%', '\_'], $term).'%';

        return $query->where(function (Builder $q) use ($like): void {
            $q->where('name_ar', 'like', $like)
                ->orWhere('name_en', 'like', $like)
                ->orWhere('brand', 'like', $like);
        });
    }
}
