<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/**
 * The shared product library: a platform-wide list of grocery products (name,
 * brand, size, barcode and a photo hosted on object storage) that supermarket
 * merchants pick from instead of typing every product by hand.
 *
 * It is NOT tenant data — one copy for the whole platform, read-only for
 * merchants. Picking a product copies it into the merchant's own menu_items
 * row (with the merchant's price), which keeps the storefront, cart and order
 * pipeline untouched: they keep reading menu_items exactly as before.
 */
return new class extends Migration
{
    public function up(): void
    {
        Schema::create('catalog_categories', function (Blueprint $table): void {
            $table->id();
            $table->string('name_ar', 120);
            $table->string('name_en', 120)->nullable();
            $table->string('slug', 140)->unique();
            $table->unsignedInteger('sort_order')->default(0);
            $table->timestamps();
        });

        Schema::create('catalog_products', function (Blueprint $table): void {
            $table->id();
            // The id in the owner's source file, so re-imports update in place.
            $table->string('external_id', 80)->nullable()->unique();
            $table->string('barcode', 40)->nullable()->index();
            $table->string('name_ar', 200);
            $table->string('name_en', 200)->nullable();
            $table->string('brand', 120)->nullable();
            $table->foreignId('catalog_category_id')->nullable()->constrained('catalog_categories')->nullOnDelete();
            $table->string('unit', 40)->nullable();
            $table->string('image_url', 1024)->nullable();
            $table->decimal('suggested_price', 10, 2)->nullable();
            $table->boolean('is_active')->default(true)->index();
            $table->timestamps();

            $table->index(['catalog_category_id', 'name_ar']);
        });

        Schema::table('menu_items', function (Blueprint $table): void {
            // Where a store product came from (null for hand-typed products).
            // Soft deletes mean a (store, product) pair can legitimately repeat,
            // so uniqueness is enforced in code against live rows only.
            $table->foreignId('catalog_product_id')->nullable()->after('image_path')
                ->constrained('catalog_products')->nullOnDelete();
            $table->index(['store_id', 'catalog_product_id']);
        });
    }

    public function down(): void
    {
        Schema::table('menu_items', function (Blueprint $table): void {
            $table->dropConstrainedForeignId('catalog_product_id');
        });
        Schema::dropIfExists('catalog_products');
        Schema::dropIfExists('catalog_categories');
    }
};
