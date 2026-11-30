<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

/**
 * When a product was last marked "featured" (best seller). The storefront
 * shows only a handful of featured products on the home screen, so the ones
 * the merchant picked most recently must come first — not whichever happen
 * to sit earliest in the menu order.
 */
return new class extends Migration
{
    public function up(): void
    {
        Schema::table('menu_items', function (Blueprint $table): void {
            $table->timestamp('featured_at')->nullable()->after('is_featured');
        });

        // Existing picks keep their relative recency.
        DB::table('menu_items')->where('is_featured', true)->update(['featured_at' => DB::raw('updated_at')]);
    }

    public function down(): void
    {
        Schema::table('menu_items', function (Blueprint $table): void {
            $table->dropColumn('featured_at');
        });
    }
};
