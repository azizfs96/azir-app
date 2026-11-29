<?php

namespace App\Domain\SmartList;

/**
 * One line of the shopper's list after interpretation: what they asked for,
 * in a shape the matcher can score against the store's products. Nothing
 * here refers to a product id or a price — those come only from our database.
 */
final class RequestedItem
{
    /**
     * @param  string[]  $keywords  search terms (Arabic + English synonyms)
     * @param  string[]  $attributes  descriptive extras ("fresh", "full fat")
     */
    public function __construct(
        public readonly string $text,
        public readonly string $name,
        public readonly ?string $brand,
        public readonly ?string $size,
        public readonly int $quantity,
        public readonly ?string $unit,
        public readonly array $keywords = [],
        public readonly array $attributes = [],
    ) {}

    public static function fromArray(array $a): self
    {
        $qty = (int) ($a['quantity'] ?? 1);

        return new self(
            text: mb_substr(trim((string) ($a['original_text'] ?? $a['text'] ?? $a['product_name'] ?? '')), 0, 160),
            name: mb_substr(trim((string) ($a['product_name'] ?? $a['name'] ?? '')), 0, 120),
            brand: self::str($a['brand'] ?? null, 60),
            size: self::str($a['size'] ?? null, 40),
            quantity: max(1, min(99, $qty)),
            unit: self::str($a['unit'] ?? null, 30),
            keywords: array_values(array_filter(array_map(fn ($k) => self::str($k, 40), (array) ($a['keywords'] ?? [])))),
            attributes: array_values(array_filter(array_map(fn ($k) => self::str($k, 40), (array) ($a['attributes'] ?? [])))),
        );
    }

    private static function str(mixed $v, int $max): ?string
    {
        if (! is_scalar($v)) {
            return null;
        }
        $s = trim((string) $v);

        return $s === '' || $s === 'null' ? null : mb_substr($s, 0, $max);
    }

    public function toArray(): array
    {
        return [
            'text' => $this->text,
            'name' => $this->name,
            'brand' => $this->brand,
            'size' => $this->size,
            'quantity' => $this->quantity,
            'unit' => $this->unit,
            'attributes' => $this->attributes,
        ];
    }
}
