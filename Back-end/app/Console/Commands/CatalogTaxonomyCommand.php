<?php

namespace App\Console\Commands;

use App\Domain\Catalog\CatalogTaxonomy;
use App\Models\CatalogCategory;
use App\Models\MenuCategory;
use App\Models\Store;
use Illuminate\Console\Command;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Storage;

/**
 * Applies the design taxonomy to the shared library and to every supermarket
 * store that mirrors it:
 *   1. stamps `group_key` / `photo_key` on catalog_categories (by name_en),
 *   2. links menu_categories to the library category they were created from
 *      (matched by Arabic name) so the storefront can group them,
 *   3. publishes the group / sub-category photos to the public disk.
 * Safe to re-run; run after every `catalog:import`.
 */
class CatalogTaxonomyCommand extends Command
{
    protected $signature = 'catalog:taxonomy {--no-photos : Skip copying the photos to the public disk}';

    protected $description = 'Fold the product library into the design\'s groups / sub-categories and publish their photos';

    private const ASSETS = __DIR__.'/../../../database/seeders/assets/catalog';

    public function handle(): int
    {
        $stamped = 0;
        $unmatched = [];
        foreach (CatalogCategory::query()->get() as $category) {
            $photo = CatalogTaxonomy::photoKeyFor((string) $category->name_en);
            if ($photo === null) {
                $unmatched[] = $category->name_en ?: $category->name_ar;
                continue;
            }
            $category->forceFill(['group_key' => CatalogTaxonomy::groupOf($photo), 'photo_key' => $photo])->save();
            $stamped++;
        }
        $this->info("Library: {$stamped} categories grouped".($unmatched ? '; unmatched: '.implode(', ', $unmatched) : ''));

        // Store categories created from the library carry the library name.
        $byName = CatalogCategory::query()->pluck('id', 'name_ar');
        $linked = 0;
        $storeIds = Store::withoutGlobalScopes()->where('business_type', 'supermarket')->pluck('id');
        MenuCategory::withoutGlobalScopes()->whereIn('store_id', $storeIds)->whereNull('catalog_category_id')
            ->chunkById(200, function ($categories) use ($byName, &$linked): void {
                foreach ($categories as $category) {
                    $id = $byName[$category->name_ar] ?? null;
                    if ($id !== null) {
                        DB::table('menu_categories')->where('id', $category->id)->update(['catalog_category_id' => $id]);
                        $linked++;
                    }
                }
            });
        $this->info("Stores: {$linked} categories linked to the library");

        if (! $this->option('no-photos')) {
            $copied = 0;
            foreach (['groups', 'subcategories'] as $dir) {
                foreach (glob(self::ASSETS."/{$dir}/*.jpg") ?: [] as $file) {
                    Storage::disk('public')->put("catalog/{$dir}/".basename($file), (string) file_get_contents($file));
                    $copied++;
                }
            }
            $this->info("Photos: {$copied} published to the public disk");
        }

        Cache::forget('catalog.categories.v1');

        return self::SUCCESS;
    }
}
