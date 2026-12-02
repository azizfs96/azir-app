<?php

namespace App\Http\Resources;

use App\Domain\Catalog\CatalogTaxonomy;
use Illuminate\Http\Request;
use Illuminate\Http\Resources\Json\JsonResource;

/** One menu section with its dishes (RestaurantEngine). */
class MenuCategoryResource extends JsonResource
{
    public function toArray(Request $request): array
    {
        $locale = app()->getLocale();

        // A supermarket category mirrored from the shared library folds into
        // one of the design's 13 groups and carries that sub-category's photo.
        $library = $this->relationLoaded('catalogCategory') ? $this->catalogCategory : null;
        $group = $library?->group_key;
        $photo = $library?->photo_key;

        return [
            'id' => $this->id,
            'name' => $this->displayName($locale),
            'name_ar' => $this->name_ar,
            'name_en' => $this->name_en,
            'image' => $this->image_path,
            'photo' => $this->when($photo !== null, fn () => CatalogTaxonomy::subcategoryPhotoUrl($photo)),
            'group' => $this->when($group !== null && isset(CatalogTaxonomy::GROUPS[$group]), fn () => [
                'key' => $group,
                'name' => $locale === 'en' ? CatalogTaxonomy::GROUPS[$group][1] : CatalogTaxonomy::GROUPS[$group][0],
                'name_ar' => CatalogTaxonomy::GROUPS[$group][0],
                'name_en' => CatalogTaxonomy::GROUPS[$group][1],
                'photo' => CatalogTaxonomy::groupPhotoUrl($group),
            ]),
            'sort_order' => $this->sort_order,
            'is_active' => $this->is_active,
            'item_count' => $this->when($this->items_count !== null, fn () => (int) $this->items_count),
            'items' => MenuItemResource::collection($this->whenLoaded('items')),
        ];
    }
}
