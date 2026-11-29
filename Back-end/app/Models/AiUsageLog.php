<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;

/**
 * One row per language-model call: tokens in/out and the estimated cost, so
 * the owner can watch what the AI features spend without a vendor dashboard.
 */
class AiUsageLog extends Model
{
    public $timestamps = false;

    protected $fillable = [
        'store_id', 'feature', 'model', 'prompt_tokens', 'completion_tokens', 'cost_usd', 'duration_ms', 'status', 'items',
    ];

    protected function casts(): array
    {
        return ['cost_usd' => 'decimal:6', 'created_at' => 'datetime'];
    }
}
