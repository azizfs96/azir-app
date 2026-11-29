<?php

namespace App\Domain\SmartList;

use App\Models\AiUsageLog;
use Illuminate\Http\Client\ConnectionException;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Log;
use Throwable;

/**
 * Turns the shopper's free text into RequestedItems with ONE call to the
 * OpenAI chat completions API, using a strict JSON schema so the answer is
 * data, not prose. The model never sees the catalogue and never produces
 * ids, prices or availability — it only reads the customer's words.
 *
 * Token usage and an estimated cost are written to ai_usage_logs for every
 * call, successful or not.
 */
final class OpenAiListInterpreter
{
    public const ENDPOINT = 'https://api.openai.com/v1/chat/completions';

    public const MAX_ITEMS = 50;

    private const SYSTEM_PROMPT = <<<'PROMPT'
You convert a customer's grocery shopping list into structured items for a Saudi supermarket app. Input may be Arabic (including Saudi dialect), English, or mixed, with spelling mistakes.
Rules:
- One entry per distinct product mentioned. Never add products that were not mentioned. Never output prices, ids or availability.
- product_name: the generic product in standard form, in the language it was written (Modern Standard Arabic if Arabic), without brand, size or quantity, spelling corrected (موية→مياه، عيش→خبز، رز→أرز، شاهي→شاي).
- brand: the brand if stated (spelling corrected, same script as written), else null.
- size: the pack size if stated, normalised like "2 L", "500 g", "5 kg", "30 pcs"; descriptive sizes as "large" or "small" (الكبير, عائلي = large); else null. An amount stated for a loose product (كيلوين طماطم, 2 kg bananas, كيلو موز) is a quantity in that unit, NOT a size.
- quantity: integer >= 1, default 1. Resolve number words and duals (كرتونين = 2, ثلاث حبات = 3, dozen = 12).
- unit: one of piece, carton, can, bag, bottle, pack, box, kg, g, l, ml, or null.
- attributes: short descriptors if stated (flavour, fat level, fresh/frozen, scent, colour).
- keywords: 2 to 5 short catalogue search terms: the standard Arabic name, common Arabic variants, and the English name.
- original_text: the customer's own words for this item.
- Maximum 50 items.
PROMPT;

    public function __construct(private readonly array $config) {}

    public function configured(): bool
    {
        return filled($this->config['key'] ?? null);
    }

    public function model(): string
    {
        return (string) ($this->config['model'] ?? 'gpt-4.1-mini');
    }

    /** @throws InterpretationFailed */
    public function interpret(string $text, ?int $storeId = null): InterpretedList
    {
        if (! $this->configured()) {
            throw new InterpretationFailed('OpenAI is not configured.');
        }

        $started = microtime(true);
        try {
            $response = Http::withToken((string) $this->config['key'])
                ->acceptJson()
                ->connectTimeout(5)
                ->timeout((int) ($this->config['timeout'] ?? 20))
                ->post(self::ENDPOINT, $this->payload($text));
        } catch (ConnectionException $e) {
            $this->log($storeId, 'timeout', 0, 0, $started, 0);
            throw new InterpretationFailed('OpenAI did not answer in time.', previous: $e);
        }

        $usage = $response->json('usage') ?? [];
        $in = (int) ($usage['prompt_tokens'] ?? 0);
        $out = (int) ($usage['completion_tokens'] ?? 0);

        if ($response->failed()) {
            $this->log($storeId, 'failed', $in, $out, $started, 0);
            Log::warning('smart-list: OpenAI request failed', ['status' => $response->status(), 'body' => mb_substr($response->body(), 0, 500)]);
            throw new InterpretationFailed('OpenAI returned HTTP '.$response->status());
        }

        $content = $response->json('choices.0.message.content');
        $refusal = $response->json('choices.0.message.refusal');
        $decoded = is_string($content) ? json_decode($content, true) : null;
        if ($refusal || ! is_array($decoded) || ! is_array($decoded['items'] ?? null)) {
            $this->log($storeId, 'failed', $in, $out, $started, 0);
            throw new InterpretationFailed('OpenAI returned an unusable answer.');
        }

        $items = [];
        foreach ($decoded['items'] as $row) {
            if (! is_array($row)) {
                continue;
            }
            $item = RequestedItem::fromArray($row);
            if ($item->name !== '') {
                $items[] = $item;
            }
        }
        $this->log($storeId, 'ok', $in, $out, $started, count($items));

        return new InterpretedList($items, 'ai');
    }

    /** The request body: a short system prompt, the customer's text, and a strict schema. */
    public function payload(string $text): array
    {
        return [
            'model' => $this->model(),
            'temperature' => 0,
            'max_tokens' => 4096,
            'messages' => [
                ['role' => 'system', 'content' => self::SYSTEM_PROMPT],
                ['role' => 'user', 'content' => $text],
            ],
            'response_format' => [
                'type' => 'json_schema',
                'json_schema' => [
                    'name' => 'shopping_list',
                    'strict' => true,
                    'schema' => [
                        'type' => 'object',
                        'additionalProperties' => false,
                        'required' => ['items'],
                        'properties' => [
                            'items' => [
                                'type' => 'array',
                                'items' => [
                                    'type' => 'object',
                                    'additionalProperties' => false,
                                    'required' => ['original_text', 'product_name', 'brand', 'size', 'quantity', 'unit', 'attributes', 'keywords'],
                                    'properties' => [
                                        'original_text' => ['type' => 'string'],
                                        'product_name' => ['type' => 'string'],
                                        'brand' => ['type' => ['string', 'null']],
                                        'size' => ['type' => ['string', 'null']],
                                        'quantity' => ['type' => 'integer'],
                                        'unit' => ['type' => ['string', 'null']],
                                        'attributes' => ['type' => 'array', 'items' => ['type' => 'string']],
                                        'keywords' => ['type' => 'array', 'items' => ['type' => 'string']],
                                    ],
                                ],
                            ],
                        ],
                    ],
                ],
            ],
        ];
    }

    private function log(?int $storeId, string $status, int $in, int $out, float $started, int $items): void
    {
        try {
            AiUsageLog::create([
                'store_id' => $storeId,
                'feature' => 'smart_list',
                'model' => $this->model(),
                'prompt_tokens' => $in,
                'completion_tokens' => $out,
                'cost_usd' => round(
                    $in * (float) ($this->config['price_in'] ?? 0) / 1_000_000
                    + $out * (float) ($this->config['price_out'] ?? 0) / 1_000_000,
                    6,
                ),
                'duration_ms' => (int) round((microtime(true) - $started) * 1000),
                'status' => $status,
                'items' => $items,
            ]);
        } catch (Throwable $e) {
            Log::warning('smart-list: could not write usage log', ['error' => $e->getMessage()]);
        }
    }
}
