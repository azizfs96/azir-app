<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Support\Facades\DB;

/**
 * The stores map is a fourth way a customer acquires a store: they tap "add
 * to my stores" on a store's card there. Entering a store from the map does
 * NOT add it (the owner's rule) — only this explicit tap, or an order, does.
 */
return new class extends Migration
{
    public function up(): void
    {
        DB::statement("ALTER TABLE `customer_stores` MODIFY `added_via` "
            ."ENUM('qr','deep_link','booking','order','map') NOT NULL DEFAULT 'qr'");
    }

    public function down(): void
    {
        DB::statement("ALTER TABLE `customer_stores` MODIFY `added_via` "
            ."ENUM('qr','deep_link','booking','order') NOT NULL DEFAULT 'qr'");
    }
};
