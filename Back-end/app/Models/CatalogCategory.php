<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\HasMany;
use Illuminate\Support\Str;

/**
 * A category of the shared product library (platform-wide, not tenant data).
 */
class CatalogCategory extends Model
{
    protected $fillable = ['name_ar', 'name_en', 'slug', 'sort_order', 'group_key', 'photo_key'];

    public function products(): HasMany
    {
        return $this->hasMany(CatalogProduct::class);
    }

    /** Find the category by name (either language) or create it. */
    public static function findOrCreateByName(string $nameAr, ?string $nameEn = null): self
    {
        $nameAr = trim($nameAr);
        $existing = static::query()->where('name_ar', $nameAr)->first();
        if ($existing) {
            return $existing;
        }

        $base = Str::slug($nameEn ?: $nameAr) ?: 'cat-'.substr(md5($nameAr), 0, 8);
        $slug = $base;
        for ($i = 2; static::query()->where('slug', $slug)->exists(); $i++) {
            $slug = "$base-$i";
        }

        return static::create(['name_ar' => $nameAr, 'name_en' => $nameEn, 'slug' => $slug]);
    }
}
