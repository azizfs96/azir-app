<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Artisan;
use Illuminate\Support\Facades\Schema;

/**
 * The smart shopping list used to load a store's whole catalogue into memory
 * to find candidates for each requested product. A supermarket carrying the
 * 20k-product library exhausted PHP's memory on every request (HTTP 500).
 *
 * Each product now carries its normalised search tokens, so the candidates
 * come from one LIKE query and only a few hundred rows are ever scored.
 * The model keeps the column fresh on save; `menu:search-index` rebuilds it.
 */
return new class extends Migration
{
    public function up(): void
    {
        Schema::table('menu_items', function (Blueprint $table) {
            $table->text('search_text')->nullable()->after('name_en');
        });

        Artisan::call('menu:search-index', ['--all' => true]);
    }

    public function down(): void
    {
        Schema::table('menu_items', function (Blueprint $table) {
            $table->dropColumn('search_text');
        });
    }
};
