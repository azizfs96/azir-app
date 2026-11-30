<?php

namespace App\Http\Resources;

use Illuminate\Http\Request;
use Illuminate\Http\Resources\Json\JsonResource;

/** One dish, localized for the requesting client (RestaurantEngine). */
class MenuItemResource extends JsonResource
{
    public function toArray(Request $request): array
    {
        $locale = app()->getLocale();
        // The customer storefront (/stores/{token}…) is downloaded by phones on
        // every open — a supermarket can carry thousands of items — so it omits
        // the merchant-only fields and the nulls/empties the app defaults anyway.
        // The merchant dashboard keeps the full row.
        $public = $request->is('api/*/stores/*') || $request->is('stores/*');
        $description = $locale === 'en' ? ($this->description_en ?: $this->description_ar) : $this->description_ar;
        $compareAt = $this->compare_at_price !== null ? (float) $this->compare_at_price : null;
        $discount = $this->discountPercent();

        return [
            'id' => $this->id,
            'name' => $this->displayName($locale),
            'name_ar' => $this->when(! $public, $this->name_ar),
            'name_en' => $this->when(! $public, $this->name_en),
            'description' => $this->when(! $public || $description !== null, $description),
            'image' => $this->image_path,
            'catalog_product_id' => $this->when(! $public, $this->catalog_product_id),
            // Brand is known for library products; only sent when the relation was loaded.
            'brand' => $this->whenLoaded('catalogProduct', fn () => $this->catalogProduct?->brand),
            'price' => (float) $this->price,
            // Grocery fields (null for a restaurant dish).
            'compare_at_price' => $this->when(! $public || $compareAt !== null, $compareAt),
            'discount_percent' => $this->when(! $public || $discount !== null, $discount),
            'unit' => $this->when(! $public || $this->unit !== null, $this->unit),
            'stock_quantity' => $this->when(! $public || $this->stock_quantity !== null, $this->stock_quantity),
            'in_stock' => $this->inStock(),
            'calories' => $this->when(! $public || $this->calories !== null, $this->calories),
            'category_id' => $this->menu_category_id,
            'is_available' => $this->is_available,
            'is_active' => $this->when(! $public, $this->is_active),
            'is_featured' => $this->when(! $public || $this->is_featured, (bool) $this->is_featured),
            // Newest pick first on the storefront's "best sellers".
            'featured_at' => $this->when(
                (bool) $this->is_featured && $this->featured_at !== null,
                fn () => $this->featured_at?->toIso8601String(),
            ),
            'sort_order' => $this->when(! $public, $this->sort_order),
            'option_groups' => $this->when(
                ! $public || ($this->relationLoaded('optionGroups') && $this->optionGroups->isNotEmpty()),
                fn () => MenuOptionGroupResource::collection($this->whenLoaded('optionGroups')),
            ),
        ];
    }
}
