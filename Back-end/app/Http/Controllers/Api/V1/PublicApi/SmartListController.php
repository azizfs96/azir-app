<?php

namespace App\Http\Controllers\Api\V1\PublicApi;

use App\Domain\Discovery\StoreResolver;
use App\Domain\SmartList\ArabicText;
use App\Domain\SmartList\HeuristicListParser;
use App\Domain\SmartList\InterpretationFailed;
use App\Domain\SmartList\InterpretedList;
use App\Domain\SmartList\OpenAiListInterpreter;
use App\Domain\SmartList\ShoppingListMatcher;
use App\Engines\BusinessEngineRegistry;
use App\Http\Controllers\Controller;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\Log;

/**
 * POST /stores/{token}/smart-list — the AI shopping list.
 *
 * The customer pastes a whole list ("أبغى حليب المراعي 2 لتر، رز أبو كاس 5
 * كيلو، 3 علب تونة…"); the language model turns it into structured requests
 * (one call per list, cached by text), and the matcher answers each request
 * from this store's own products. Nothing the model says touches prices,
 * stock or the catalogue — those come from menu_items, and the cart and
 * checkout that follow are the ordinary ones.
 *
 * Public like the storefront (browsing needs no sign-in), so it is rate
 * limited per IP and capped in length to keep the model bill bounded.
 */
class SmartListController extends Controller
{
    public const MAX_TEXT = 2000;

    public function __construct(
        private readonly StoreResolver $resolver,
        private readonly BusinessEngineRegistry $engines,
        private readonly OpenAiListInterpreter $ai,
        private readonly HeuristicListParser $heuristic,
        private readonly ShoppingListMatcher $matcher,
    ) {}

    public function __invoke(string $token, Request $request): JsonResponse
    {
        $data = $request->validate([
            'text' => ['required', 'string', 'min:2', 'max:'.self::MAX_TEXT],
        ]);

        $store = $this->resolver->resolve($token);
        if ($store === null) {
            return response()->json(['message' => __('errors.invalid_store_code'), 'error_code' => 'STORE_NOT_FOUND'], 404);
        }
        if ($this->engines->for($store)->key() !== 'supermarket') {
            return response()->json(['message' => __('errors.smart_list_unavailable'), 'error_code' => 'SMART_LIST_UNAVAILABLE'], 422);
        }

        $text = trim($data['text']);
        $notice = null;
        $list = $this->interpret($text, $store->id, $notice);

        if ($list === null) {
            return response()->json(['message' => __('errors.smart_list_ai_unavailable'), 'error_code' => 'AI_UNAVAILABLE'], 503);
        }
        if ($list->items === []) {
            return response()->json(['message' => __('errors.smart_list_empty'), 'error_code' => 'SMART_LIST_EMPTY'], 422);
        }
        if (count($list->items) > OpenAiListInterpreter::MAX_ITEMS) {
            return response()->json(['message' => __('errors.smart_list_too_long'), 'error_code' => 'SMART_LIST_TOO_LONG'], 422);
        }

        $results = $this->matcher->match($store, $list->items);

        // "بيبسي شطه حليب" — several products typed in one breath with no
        // punctuation. When the whole phrase matched nothing, try each word as
        // its own product; keep the split only if it actually finds things.
        if ($list->source === 'heuristic' && count($results) === 1 && $results[0]['status'] === 'unmatched'
            && ! HeuristicListParser::hasSeparators($text)) {
            $words = array_values(array_filter(ArabicText::tokens($text), fn ($w) => ! ArabicText::isNumber($w)));
            if (count($words) >= 2 && count($words) <= 8) {
                $perWord = $this->matcher->match($store, $this->heuristic->parse(implode("\n", $words)));
                if (count(array_filter($perWord, fn ($r) => $r['status'] !== 'unmatched')) >= 2) {
                    $results = $perWord;
                }
            }
        }

        $counts = ['matched' => 0, 'unavailable' => 0, 'alternative' => 0, 'unmatched' => 0];
        foreach ($results as $r) {
            $counts[$r['status']]++;
        }

        return response()->json([
            'source' => $list->source,
            'cached' => $list->cached,
            'notice' => $notice,
            'summary' => $counts + ['total' => count($results)],
            'items' => $results,
        ]);
    }

    /**
     * The model's reading of the text, cached for a day so the same list
     * (a retry, a second phone, a re-opened screen) costs nothing. Falls back
     * to the heuristic parser when the model is unconfigured or failing.
     */
    private function interpret(string $text, int $storeId, ?string &$notice): ?InterpretedList
    {
        $key = 'smartlist:v1:'.sha1(app()->getLocale().'|'.ArabicText::normalize($text));
        $cached = Cache::get($key);
        if (is_array($cached)) {
            return InterpretedList::fromArray($cached, cached: true);
        }

        if ($this->ai->configured()) {
            try {
                $list = $this->ai->interpret($text, $storeId);
                Cache::put($key, $list->toArray(), now()->addHours(24));

                return $list;
            } catch (InterpretationFailed $e) {
                Log::warning('smart-list: falling back to heuristic parser', ['reason' => $e->getMessage()]);
            }
        }

        $notice = __('errors.smart_list_fallback');
        $items = $this->heuristic->parse($text);

        return new InterpretedList($items, 'heuristic');
    }
}
