<?php

namespace App\Console\Commands;

use App\Models\MenuItem;
use Illuminate\Console\Command;
use Illuminate\Support\Facades\DB;

/**
 * Fills `menu_items.search_text` — the normalised tokens the smart shopping
 * list looks products up by. The model maintains it on every save; this is
 * for rows written around Eloquent (bulk imports) and for re-indexing after
 * the tokeniser changes.
 */
class MenuSearchIndexCommand extends Command
{
    protected $signature = 'menu:search-index {--all : Rebuild every product, not only the unindexed ones}';

    protected $description = 'Build the smart-list search text for menu items';

    public function handle(): int
    {
        $query = MenuItem::withoutGlobalScopes()
            ->withTrashed()
            ->with('catalogProduct:id,brand,barcode')
            ->select(['id', 'name_ar', 'name_en', 'unit', 'catalog_product_id', 'search_text']);
        if (! $this->option('all')) {
            $query->whereNull('search_text');
        }

        $done = 0;
        $query->chunkById(500, function ($items) use (&$done) {
            foreach ($items as $item) {
                DB::table('menu_items')->where('id', $item->id)->update(['search_text' => $item->buildSearchText()]);
                $done++;
            }
        });

        $this->info("Indexed {$done} products.");

        return self::SUCCESS;
    }
}
