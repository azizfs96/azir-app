<?php

namespace App\Domain\Catalog;

/**
 * The supermarket taxonomy from the owner's design ("Supermarket – Main
 * Categories" / "Categories – Subcategory Photos"): 13 main groups, each
 * with a handful of sub-categories that carry a photo. The shared product
 * library (~100 raw categories imported from the EasyApp file) is folded onto
 * the 81 design sub-categories here, by the library category's English name.
 *
 * Photos live on the public disk under `catalog/groups/<group>.png` and
 * `catalog/subcategories/<photo_key>.png` (exported from the Figma file).
 */
final class CatalogTaxonomy
{
    /** group key => [name_ar, name_en] in the design's order. */
    public const GROUPS = [
        'fruits_vegetables' => ['الخضار والفواكه', 'Fruits & Vegetables'],
        'meat_poultry' => ['لحوم ودواجن', 'Meat & Poultry'],
        'dairy_cheese' => ['ألبان وأجبان', 'Dairy & Cheese'],
        'bakery_breakfast' => ['مخبوزات وفطور', 'Bakery & Breakfast'],
        'beverages' => ['مشروبات', 'Beverages'],
        'tea_coffee' => ['شاي وقهوة', 'Tea & Coffee'],
        'snacks_sweets' => ['سناكس وحلويات', 'Snacks & Sweets'],
        'frozen' => ['المجمدات', 'Frozen'],
        'pantry' => ['مواد غذائية', 'Pantry'],
        'personal_care' => ['عناية شخصية', 'Personal Care'],
        'mother_baby' => ['الأم والطفل', 'Mother & Baby'],
        'cleaning_home' => ['منظفات ومنزل', 'Cleaning & Home'],
        'pets' => ['حيوانات أليفة', 'Pets'],
    ];

    /**
     * photo key => [group, name_ar, name_en, [library category name_en ...]].
     * A library category listed under a sub-category takes that sub-category's
     * photo and group; anything not listed stays ungrouped (emoji fallback).
     */
    public const SUBCATEGORIES = [
        'fruits_vegetables' => ['fruits_vegetables', 'خضار وفواكه', 'Fruits & Vegetables', ['Fruits Vegetables']],

        'meat_seafood' => ['meat_poultry', 'لحوم ومأكولات بحرية', 'Meat & Seafood', ['Meat & Seafood']],
        'fresh_poultry_meat' => ['meat_poultry', 'دجاج ولحوم طازجة', 'Fresh Poultry & Meat', ['Fresh Poultry Meat']],

        'healthy_dairy' => ['dairy_cheese', 'ألبان صحية', 'Healthy Dairy', ['Healthy Milk Dairy']],
        'deli' => ['dairy_cheese', 'ركن الأجبان والبارد', 'Deli', ['Deli', 'Deli Counter']],
        'cheese' => ['dairy_cheese', 'أجبان ولبنة', 'Cheese', ['Cheese']],
        'milk_laban' => ['dairy_cheese', 'حليب ولبن', 'Milk & Laban', ['Milk & Laban', 'Milk']],
        'dairy_eggs' => ['dairy_cheese', 'ألبان وبيض', 'Dairy & Eggs', ['Dairy & Eggs', 'Dairy Eggs']],

        'spreads_honey_cereals' => ['bakery_breakfast', 'مربيات وعسل وحبوب', 'Spreads, Honey & Cereals', ['Spreads Honey Cereals']],
        'healthy_breakfast' => ['bakery_breakfast', 'فطور صحي', 'Healthy Breakfast', ['Healthy Breakfast 1']],
        'dates' => ['bakery_breakfast', 'التمور', 'Dates', ['Dates']],
        'breakfast' => ['bakery_breakfast', 'الفطور', 'Breakfast', ['Breakfast']],
        'bakery' => ['bakery_breakfast', 'خبز ومخبوزات', 'Bakery', ['Bakery', 'Bread Bakery']],

        'fresh_juices' => ['beverages', 'عصائر طازجة', 'Fresh Juices', ['Fresh Juices']],
        'healthy_drinks' => ['beverages', 'مشروبات صحية', 'Healthy Drinks', ['Healthy Drinks 1']],
        'juices' => ['beverages', 'العصائر', 'Juices', ['Juices']],
        'soft_energy_drinks' => ['beverages', 'غازية وطاقة', 'Soft & Energy Drinks', ['Soft Energy Drinks']],
        'water_ice' => ['beverages', 'ماء وثلج', 'Water & Ice', ['Water & Ice']],
        'beverages' => ['beverages', 'المشروبات', 'Beverages', ['Beverages']],
        'iced_drinks' => ['beverages', 'مشروبات مثلجة', 'Iced Drinks', ['Iced Drinks']],
        'energy_malt' => ['beverages', 'طاقة وشعير', 'Energy & Malt', ['Energy Drinks Malt']],

        'specialty_coffee' => ['tea_coffee', 'قهوة مختصة', 'Specialty Coffee', ['Specialty Coffee']],
        'tea' => ['tea_coffee', 'الشاي', 'Tea', ['Tea']],
        'ready_coffee' => ['tea_coffee', 'قهوة جاهزة', 'Ready Coffee', ['Coffee Now Dose']],
        'coffee' => ['tea_coffee', 'القهوة', 'Coffee', ['Coffee']],
        'tea_coffee' => ['tea_coffee', 'شاي وقهوة', 'Tea & Coffee', ['Tea & Coffee']],

        'sweets' => ['snacks_sweets', 'حلى', 'Sweets', ['Sweets']],
        'candies_gums' => ['snacks_sweets', 'حلويات وعلكة', 'Candies & Gums', ['C Ies Gums']],
        'healthy_snacks' => ['snacks_sweets', 'سناكات صحية', 'Healthy Snacks', ['Healthy Snacks 1']],
        'salty_snacks' => ['snacks_sweets', 'سناكات مالحة', 'Salty Snacks', ['Salty Snacks']],
        'snacks' => ['snacks_sweets', 'سناكات', 'Snacks', ['Snacks']],
        'chocolate_candy' => ['snacks_sweets', 'شوكولاتة وحلويات', 'Chocolate & Candy', ['Chocolate & Candy']],
        'nuts_dried_fruits' => ['snacks_sweets', 'مكسرات وفواكه مجففة', 'Nuts & Dried Fruits', ['Nuts Seeds Dried Fruits']],
        'wafer_waffle' => ['snacks_sweets', 'ويفر ووافل', 'Wafer & Waffle', ['Wafer Waffel']],
        'biscuits_cookies' => ['snacks_sweets', 'بسكويت وكوكيز', 'Biscuits & Cookies', ['Biscuits Cookies', 'Cake Biscuits']],
        'chocolate_cakes' => ['snacks_sweets', 'شوكولاتة وكيك', 'Chocolate Cakes', ['Chocolate Cakes']],

        'healthy_frozen' => ['frozen', 'مجمدات صحية', 'Healthy Frozen', ['Healthy Frozen']],
        'ready_to_eat' => ['frozen', 'وجبات جاهزة', 'Ready to Eat', ['Ready To Eat']],
        'ice_cream' => ['frozen', 'آيس كريم', 'Ice Cream', ['Ice Cream']],
        'frozen_food' => ['frozen', 'أطعمة مجمدة', 'Frozen Food', ['Frozen Food']],

        'family_packs' => ['pantry', 'عبوات عائلية', 'Family Packs', ['Family Sized Packs']],
        'baking_sugar' => ['pantry', 'مستلزمات الخبز والسكر', 'Baking & Sugar', ['Baking & Sugar']],
        'cooking_needs' => ['pantry', 'مستلزمات الطبخ', 'Cooking Needs', ['Oil Flour Cooking Needs', 'Oil Flour Cooking Needs 2']],
        'sauces_dressings' => ['pantry', 'صلصات وتتبيلات', 'Sauces & Dressings', ['Sauces & Dressings', 'Cooking Sauces']],
        'oils_nuts' => ['pantry', 'زيوت وبهارات ومكسرات', 'Oils & Nuts', ['Oils, Seasoning & Nuts']],
        'rice_pasta_grains' => ['pantry', 'أرز ومكرونة وحبوب', 'Rice, Pasta & Grains', ['Pasta Rice Grains 2', 'Rice, Pasta & Canned Food']],
        'noodles_asian' => ['pantry', 'نودلز وآسيوي', 'Noodles & Asian', ['Noodles Asian Corner']],
        'healthy_cooking' => ['pantry', 'طبخ صحي', 'Healthy Cooking', ['Healthy Cooking 1']],
        'canned_food' => ['pantry', 'معلبات', 'Canned Food', ['Canned Food']],
        'spices' => ['pantry', 'بهارات وتوابل', 'Spices', ['Spices Seasoning']],

        'deodorants' => ['personal_care', 'مزيلات العرق', 'Deodorants', ['Deodorants']],
        'oral_care' => ['personal_care', 'العناية بالفم والأسنان', 'Oral Care', ['Oral Care']],
        'skin_care' => ['personal_care', 'العناية بالبشرة', 'Skin Care', ['Skin Care']],
        'feminine_care' => ['personal_care', 'العناية النسائية', 'Feminine Care', ['Feminine Care']],
        'bath_body' => ['personal_care', 'استحمام وعناية بالجسم', 'Bath & Body', ['Bath & Body', 'Bath Shower']],
        'hair_care' => ['personal_care', 'العناية بالشعر', 'Hair Care', ['Hair Care']],
        'elderly_care' => ['personal_care', 'رعاية كبار السن', 'Elderly Care', ['Elderly Care']],
        'men_care' => ['personal_care', 'عناية الرجال', 'Men Care', ['Men Care']],
        'first_aid' => ['personal_care', 'الإسعافات الأولية', 'First Aid', ['First Aid']],
        'moisturizers' => ['personal_care', 'المرطبات', 'Moisturizers', ['Moisturizers']],

        'baby_feeding' => ['mother_baby', 'مستلزمات الرضاعة', 'Baby Feeding', ['Baby Feeding', 'Feeding Essentials']],
        'baby_bath' => ['mother_baby', 'استحمام الطفل', 'Baby Bath', ['Baby Bath Care']],
        'baby_food' => ['mother_baby', 'أغذية الأطفال', 'Baby Food', ['Baby Food']],
        'baby_care' => ['mother_baby', 'العناية بالطفل', 'Baby Care', ['Baby Care']],
        'baby_formula' => ['mother_baby', 'حليب الأطفال', 'Baby Formula', ['Baby Formula', 'Formula']],
        'diapers_wipes' => ['mother_baby', 'حفاضات ومناديل', 'Diapers & Wipes', ['Diapers & Wipes', 'Diapers Wipes']],

        'air_fresheners_bakhoor' => ['cleaning_home', 'معطرات الجو والبخور', 'Air Fresheners & Bakhoor', ['Air Fresheners Bakhoor']],
        'dishwashing' => ['cleaning_home', 'غسل الصحون', 'Dishwashing', ['Dishwashing']],
        'tissues_rolls' => ['cleaning_home', 'مناديل ومحارم', 'Tissues & Rolls', ['Tissues & Rolls', 'Tissues Rolls']],
        'disposables' => ['cleaning_home', 'المستهلكات', 'Disposables', ['Disposables', 'Disposables New', 'Disposable Cutlery']],
        'laundry' => ['cleaning_home', 'منظفات الغسيل', 'Laundry', ['Laundry Care', 'Detergents']],
        'household_cleaning' => ['cleaning_home', 'منظفات المنزل', 'Household Cleaning', ['Household Cleaning', 'Cleaning Agents']],
        'home_improvement' => ['cleaning_home', 'أدوات المنزل والصيانة', 'Home Improvement', ['Home Improvement']],
        'kitchen_dining' => ['cleaning_home', 'أدوات المطبخ والسفرة', 'Kitchen & Dining', ['Kitchen & Dining', 'Household Gathering Essentials']],
        'laundry_additives' => ['cleaning_home', 'إضافات الغسيل', 'Laundry Additives', ['Laundry Additives']],
        'cleaning_tools' => ['cleaning_home', 'أدوات التنظيف', 'Cleaning Tools', ['Cleaning Tools']],

        'other_pets' => ['pets', 'حيوانات أخرى', 'Other Pets', ['Other Pets']],
        'pet_hygiene' => ['pets', 'نظافة ومكملات الحيوانات', 'Pet Hygiene', ['Pets Hygiene Supplements']],
        'dogs' => ['pets', 'الكلاب', 'Dogs', ['Dogs']],
        'pet_essentials' => ['pets', 'مستلزمات الحيوانات', 'Pet Essentials', ['Pets']],
        'cats' => ['pets', 'القطط', 'Cats', ['Cat']],
    ];

    /** Library category name_en => photo key. */
    public static function photoKeyFor(string $libraryNameEn): ?string
    {
        static $index = null;
        if ($index === null) {
            $index = [];
            foreach (self::SUBCATEGORIES as $photo => [, , , $names]) {
                foreach ($names as $name) {
                    $index[mb_strtolower(trim($name))] = $photo;
                }
            }
        }

        return $index[mb_strtolower(trim($libraryNameEn))] ?? null;
    }

    public static function groupOf(string $photoKey): ?string
    {
        return self::SUBCATEGORIES[$photoKey][0] ?? null;
    }

    public static function groupPhotoUrl(string $group): string
    {
        // Fruits & vegetables is the featured group in the design: two photos.
        $file = $group === 'fruits_vegetables' ? 'fruits_vegetables_a' : $group;

        return asset("storage/catalog/groups/{$file}.jpg");
    }

    public static function subcategoryPhotoUrl(string $photoKey): string
    {
        return asset("storage/catalog/subcategories/{$photoKey}.jpg");
    }

    /** The 13 groups as the storefront lists them (key, names, photo). */
    public static function groups(): array
    {
        $out = [];
        $english = app()->getLocale() === 'en';
        foreach (self::GROUPS as $key => [$ar, $en]) {
            $out[] = [
                'key' => $key,
                'name' => $english ? $en : $ar,
                'name_ar' => $ar,
                'name_en' => $en,
                'photo' => self::groupPhotoUrl($key),
            ];
        }

        return $out;
    }
}
