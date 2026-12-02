<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/**
 * The design's two-level supermarket taxonomy: every library category folds
 * into one of 13 groups and carries a photo key (see CatalogTaxonomy). A
 * store category created from the library remembers which library category
 * it mirrors, so the storefront can group it and show the right photo.
 */
return new class extends Migration
{
    public function up(): void
    {
        Schema::table('catalog_categories', function (Blueprint $table): void {
            $table->string('group_key', 40)->nullable()->index()->after('slug');
            $table->string('photo_key', 60)->nullable()->after('group_key');
        });

        Schema::table('menu_categories', function (Blueprint $table): void {
            $table->foreignId('catalog_category_id')->nullable()->after('store_id')
                ->constrained('catalog_categories')->nullOnDelete();
        });
    }

    public function down(): void
    {
        Schema::table('menu_categories', function (Blueprint $table): void {
            $table->dropConstrainedForeignId('catalog_category_id');
        });
        Schema::table('catalog_categories', function (Blueprint $table): void {
            $table->dropColumn(['group_key', 'photo_key']);
        });
    }
};
