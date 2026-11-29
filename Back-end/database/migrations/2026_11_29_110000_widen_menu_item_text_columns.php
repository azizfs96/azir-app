<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/**
 * Library products carry longer names ("شامبو سائل للأبنية … ٢.٩ لتر + شامبو …")
 * and absolute photo URLs; copying them into menu_items must not truncate.
 * Matches catalog_products (names 200, image 1024).
 */
return new class extends Migration
{
    public function up(): void
    {
        Schema::table('menu_items', function (Blueprint $table): void {
            $table->string('name_ar', 200)->change();
            $table->string('name_en', 200)->nullable()->change();
            $table->string('image_path', 1024)->nullable()->change();
        });
    }

    public function down(): void
    {
        Schema::table('menu_items', function (Blueprint $table): void {
            $table->string('name_ar', 120)->change();
            $table->string('name_en', 120)->nullable()->change();
            $table->string('image_path', 255)->nullable()->change();
        });
    }
};
