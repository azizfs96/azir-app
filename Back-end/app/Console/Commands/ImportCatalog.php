<?php

namespace App\Console\Commands;

use App\Models\CatalogCategory;
use App\Models\CatalogProduct;
use Illuminate\Console\Command;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\LazyCollection;

/**
 * Loads (or refreshes) the shared product library from the owner's file.
 *
 *   php artisan catalog:import storage/app/catalog.csv
 *   php artisan catalog:import products.json --map=name_ar:title,image_url:photo
 *
 * Accepts CSV/TSV (first row = headers) or JSON (an array of objects, or an
 * object with a top-level array). Columns are matched by name, case- and
 * punctuation-insensitive, against common spellings; `--map` overrides any of
 * them. Rows are upserted in chunks keyed by external id (falling back to
 * barcode, then to name + brand), so running it again updates in place and
 * never duplicates. Safe to run while the dashboard is in use: each chunk is
 * one short transaction and existing rows keep their ids.
 */
class ImportCatalog extends Command
{
    protected $signature = 'catalog:import
        {path : CSV, TSV or JSON file}
        {--map= : Override column names, e.g. name_ar:title,image_url:photo}
        {--base-url= : Prefix for relative image paths (e.g. https://cdn.example.com/)}
        {--deactivate-missing : Mark products absent from this file as inactive}
        {--dry-run : Parse and report without writing}';

    protected $description = 'Import the shared grocery product library from a CSV/JSON file';

    /** Our field → accepted source column names (normalised: lowercase, [a-z0-9] only). */
    private const ALIASES = [
        'external_id' => ['externalid', 'id', 'productid', 'sku', 'code', 'itemid', 'ref'],
        'barcode' => ['barcode', 'ean', 'upc', 'gtin'],
        'name_ar' => ['namear', 'name', 'title', 'productname', 'arabicname', 'titlear', 'اسم', 'الاسم', 'اسمالمنتج'],
        'name_en' => ['nameen', 'englishname', 'titleen', 'nameenglish'],
        'brand' => ['brand', 'brandname', 'manufacturer', 'العلامة', 'الماركة'],
        'category' => ['category', 'categoryname', 'categoryar', 'department', 'section', 'القسم', 'التصنيف', 'الفئة'],
        'category_en' => ['categoryen', 'departmenten'],
        'unit' => ['unit', 'size', 'weight', 'pack', 'packsize', 'الوحدة', 'الحجم', 'الوزن'],
        'image_url' => ['imageurl', 'image', 'photo', 'picture', 'img', 'imagelink', 'url', 'link', 'r2url', 'الصورة', 'رابطالصورة'],
        'suggested_price' => ['price', 'suggestedprice', 'rrp', 'السعر'],
    ];

    public function handle(): int
    {
        $path = $this->argument('path');
        if (! is_file($path)) {
            $this->error("File not found: $path");

            return self::FAILURE;
        }

        $rows = $this->rows($path);
        $first = $rows->first();
        if ($first === null) {
            $this->error('The file has no rows.');

            return self::FAILURE;
        }

        $map = $this->columnMap(array_keys($first));
        if (! isset($map['name_ar'])) {
            $this->error('Could not find a product name column. Columns: '.implode(', ', array_keys($first)).
                '. Use --map=name_ar:<column>.');

            return self::FAILURE;
        }
        $this->info('Column mapping: '.collect($map)->map(fn ($src, $dst) => "$dst ← $src")->implode(', '));

        $baseUrl = rtrim((string) $this->option('base-url'), '/');
        $dry = (bool) $this->option('dry-run');
        $categoryIds = [];
        $seenKeys = [];
        $imported = 0;
        $skipped = 0;
        $bar = $this->output->createProgressBar();
        $bar->start();

        foreach ($rows->chunk(500) as $chunk) {
            $records = [];
            foreach ($chunk as $raw) {
                $r = $this->normalise($raw, $map, $baseUrl);
                if ($r === null) {
                    $skipped++;
                    continue;
                }
                $catName = $r['_category'];
                $catId = null;
                if ($catName !== null) {
                    $catId = $categoryIds[$catName] ??= $dry
                        ? 0
                        : CatalogCategory::findOrCreateByName($catName, $r['_category_en'])->id;
                }
                unset($r['_category'], $r['_category_en']);
                $r['catalog_category_id'] = $catId ?: null;
                $r['is_active'] = true;
                $r['updated_at'] = now();
                $r['created_at'] = now();
                $seenKeys[] = $r['external_id'];
                $records[$r['external_id']] = $r; // last one wins within a chunk
                $imported++;
            }
            if (! $dry && $records !== []) {
                DB::transaction(fn () => CatalogProduct::query()->upsert(
                    array_values($records),
                    ['external_id'],
                    ['barcode', 'name_ar', 'name_en', 'brand', 'catalog_category_id', 'unit', 'image_url', 'suggested_price', 'is_active', 'updated_at'],
                ));
            }
            $bar->advance(count($chunk));
        }
        $bar->finish();
        $this->newLine();

        if (! $dry && $this->option('deactivate-missing') && $seenKeys !== []) {
            $n = CatalogProduct::query()->whereNotIn('external_id', $seenKeys)->update(['is_active' => false]);
            $this->info("Deactivated $n products that are not in this file.");
        }

        // The dashboard caches the category list; a fresh import changes it.
        Cache::forget('catalog.categories.v1');

        $this->info(($dry ? '[dry run] ' : '')."Imported $imported products ($skipped rows skipped). ".
            'Library now holds '.CatalogProduct::query()->count().' products in '.CatalogCategory::query()->count().' categories.');

        return self::SUCCESS;
    }

    /** @return LazyCollection<int, array<string, mixed>> */
    private function rows(string $path): LazyCollection
    {
        $ext = strtolower(pathinfo($path, PATHINFO_EXTENSION));
        if ($ext === 'json') {
            $data = json_decode((string) file_get_contents($path), true, 512, JSON_THROW_ON_ERROR);
            if (is_array($data) && ! array_is_list($data)) {
                // {"products": [...]} or {"data": [...]} — take the first list.
                $data = collect($data)->first(fn ($v) => is_array($v) && array_is_list($v)) ?? [];
            }

            return LazyCollection::make(fn () => yield from (array) $data)->filter(fn ($r) => is_array($r));
        }

        $delimiter = $ext === 'tsv' ? "\t" : ',';

        return LazyCollection::make(function () use ($path, $delimiter) {
            $h = fopen($path, 'r');
            if ($h === false) {
                return;
            }
            $headers = null;
            while (($line = fgetcsv($h, 0, $delimiter, '"', '\\')) !== false) {
                if ($headers === null) {
                    // Strip a UTF-8 BOM from the first header (Excel exports one).
                    $line[0] = preg_replace('/^\xEF\xBB\xBF/', '', (string) $line[0]);
                    $headers = array_map(fn ($hdr) => trim((string) $hdr), $line);
                    continue;
                }
                if (count($line) === 1 && trim((string) $line[0]) === '') {
                    continue;
                }
                $row = [];
                foreach ($headers as $i => $name) {
                    $row[$name] = $line[$i] ?? null;
                }
                yield $row;
            }
            fclose($h);
        });
    }

    /** @return array<string, string> our field → source column */
    private function columnMap(array $columns): array
    {
        $norm = fn (string $s) => preg_replace('/[^a-z0-9\x{0600}-\x{06FF}]/u', '', mb_strtolower($s));
        $byNorm = [];
        foreach ($columns as $c) {
            $byNorm[$norm($c)] = $c;
        }
        $map = [];
        foreach (self::ALIASES as $field => $aliases) {
            foreach ($aliases as $alias) {
                if (isset($byNorm[$alias])) {
                    $map[$field] = $byNorm[$alias];
                    break;
                }
            }
        }
        foreach (array_filter(explode(',', (string) $this->option('map'))) as $pair) {
            [$field, $col] = array_pad(explode(':', $pair, 2), 2, null);
            if ($field && $col) {
                $map[trim($field)] = trim($col);
            }
        }

        return $map;
    }

    /** @return array<string, mixed>|null */
    private function normalise(array $raw, array $map, string $baseUrl): ?array
    {
        $get = function (string $field) use ($raw, $map): ?string {
            $col = $map[$field] ?? null;
            if ($col === null || ! array_key_exists($col, $raw)) {
                return null;
            }
            $v = is_scalar($raw[$col]) ? trim((string) $raw[$col]) : null;

            return $v === '' ? null : $v;
        };

        $name = $get('name_ar');
        if ($name === null) {
            return null;
        }
        $brand = $get('brand');
        $barcode = $get('barcode');
        $external = $get('external_id') ?? $barcode ?? substr(md5($name.'|'.$brand), 0, 32);

        $image = $get('image_url');
        if ($image !== null && $baseUrl !== '' && ! preg_match('#^https?://#i', $image)) {
            $image = $baseUrl.'/'.ltrim($image, '/');
        }
        $price = $get('suggested_price');
        $price = $price === null ? null : (float) preg_replace('/[^0-9.]/', '', $price);

        return [
            'external_id' => mb_substr($external, 0, 80),
            'barcode' => $barcode ? mb_substr($barcode, 0, 40) : null,
            'name_ar' => mb_substr($name, 0, 200),
            'name_en' => ($en = $get('name_en')) ? mb_substr($en, 0, 200) : null,
            'brand' => $brand ? mb_substr($brand, 0, 120) : null,
            'unit' => ($u = $get('unit')) ? mb_substr($u, 0, 40) : null,
            'image_url' => $image ? mb_substr($image, 0, 1024) : null,
            'suggested_price' => $price !== null && $price > 0 ? round($price, 2) : null,
            '_category' => $get('category'),
            '_category_en' => $get('category_en'),
        ];
    }
}
