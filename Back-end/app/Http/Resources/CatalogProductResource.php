<?php

namespace App\Http\Resources;

use Illuminate\Http\Request;
use Illuminate\Http\Resources\Json\JsonResource;

/** A shared-library product as the merchant dashboard lists it. */
class CatalogProductResource extends JsonResource
{
    public function toArray(Request $request): array
    {
        return [
            'id' => $this->id,
            'name_ar' => $this->name_ar,
            'name_en' => $this->name_en,
            'brand' => $this->brand,
            'barcode' => $this->barcode,
            'unit' => $this->unit,
            'image' => $this->image_url,
            'suggested_price' => $this->suggested_price === null ? null : (float) $this->suggested_price,
            'category' => $this->whenLoaded('category', fn () => $this->category === null ? null : [
                'id' => $this->category->id,
                'name_ar' => $this->category->name_ar,
                'name_en' => $this->category->name_en,
            ]),
            // The id of this store's copy, when the merchant already sells it.
            'menu_item_id' => $this->menu_item_id ?? null,
        ];
    }
}
