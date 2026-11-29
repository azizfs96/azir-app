<?php

namespace App\Domain\SmartList;

/** The interpreter's answer: the items plus where they came from. */
final class InterpretedList
{
    /** @param  RequestedItem[]  $items */
    public function __construct(
        public readonly array $items,
        public readonly string $source, // 'ai' | 'heuristic'
        public readonly bool $cached = false,
    ) {}

    public function toArray(): array
    {
        return [
            'source' => $this->source,
            'items' => array_map(fn (RequestedItem $i) => [
                'original_text' => $i->text, 'product_name' => $i->name, 'brand' => $i->brand, 'size' => $i->size,
                'quantity' => $i->quantity, 'unit' => $i->unit, 'keywords' => $i->keywords, 'attributes' => $i->attributes,
            ], $this->items),
        ];
    }

    public static function fromArray(array $a, bool $cached = false): self
    {
        return new self(
            array_map(RequestedItem::fromArray(...), $a['items'] ?? []),
            (string) ($a['source'] ?? 'ai'),
            $cached,
        );
    }
}
