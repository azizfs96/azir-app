<?php

namespace App\Domain\Merchant;

use App\Models\Branch;
use Carbon\CarbonInterface;

/**
 * Turns a week of branch_schedules into one readable line.
 *
 *   الأحد - الخميس · 10:00 ص - 10:00 م
 *   Sun - Thu · 10:00 AM - 10:00 PM
 *
 * Computed server-side so every client renders identical text, and so the
 * grouping logic (which days share hours) lives in one place rather than being
 * reimplemented in Flutter and React.
 */
class OpeningHoursSummary
{
    /** 0 = Sunday, matching branch_schedules.day_of_week. */
    private const DAYS_AR = ['الأحد', 'الإثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت'];

    private const DAYS_EN = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];

    /**
     * @return array{days: string, hours: string, is_open_now: bool}|null
     */
    public static function for(Branch $branch, string $locale = 'ar', ?string $timezone = null): ?array
    {
        $rows = $branch->schedules->where('is_closed', false);

        if ($rows->isEmpty()) {
            return null;
        }

        // Group by the open/close pair; the biggest group is the "normal" week,
        // which is what the header should show.
        $byHours = $rows->groupBy(
            fn ($row) => substr((string) $row->opens_at, 0, 5).'-'.substr((string) $row->closes_at, 0, 5)
        );

        $dominant = $byHours->sortByDesc(fn ($group) => $group->count())->first();
        $days = $dominant->pluck('day_of_week')->unique()->sort()->values()->all();

        [$opens, $closes] = explode('-', $byHours->search($dominant));

        $labels = $locale === 'en' ? self::DAYS_EN : self::DAYS_AR;

        return [
            'days' => self::describeDays($days, $labels),
            'hours' => self::formatTime($opens, $locale).' - '.self::formatTime($closes, $locale),
            'is_open_now' => self::isBranchOpenNow($branch, $timezone),
        ];
    }

    /**
     * "Sun - Thu" for a run, "Sun, Tue, Thu" when the days are scattered.
     *
     * @param  array<int, int>  $days
     * @param  array<int, string>  $labels
     */
    private static function describeDays(array $days, array $labels): string
    {
        if ($days === []) {
            return '';
        }

        if (count($days) === 7) {
            return $labels[0].' - '.$labels[6];
        }

        $isConsecutive = true;

        for ($i = 1; $i < count($days); $i++) {
            if ($days[$i] !== $days[$i - 1] + 1) {
                $isConsecutive = false;
                break;
            }
        }

        if ($isConsecutive && count($days) > 1) {
            return $labels[$days[0]].' - '.$labels[$days[count($days) - 1]];
        }

        return implode('، ', array_map(fn (int $d) => $labels[$d], $days));
    }

    private static function formatTime(string $time, string $locale): string
    {
        [$hour, $minute] = array_pad(explode(':', $time), 2, '00');
        $hour = (int) $hour;

        $period = $locale === 'en'
            ? ($hour < 12 ? 'AM' : 'PM')
            : ($hour < 12 ? 'ص' : 'م');

        $display = $hour % 12 === 0 ? 12 : $hour % 12;

        return "{$display}:{$minute} {$period}";
    }

    /**
     * Whether the branch is open at this moment, in ITS timezone.
     */
    public static function isBranchOpenNow(Branch $branch, ?string $timezone = null): bool
    {
        return self::currentShiftEnd($branch, $timezone) !== null;
    }

    /**
     * "2:00 ص" — when the shift the branch is currently in ends, in its own
     * timezone; null when it is closed right now.
     */
    public static function closesAt(Branch $branch, string $locale = 'ar', ?string $timezone = null): ?string
    {
        $end = self::currentShiftEnd($branch, $timezone);

        return $end === null ? null : self::formatTime($end->format('H:i'), $locale);
    }

    /**
     * "4:00 م" — when a closed branch next opens (today or tomorrow), in its
     * own timezone; null when it is open now or has no upcoming shift.
     */
    public static function opensAt(Branch $branch, string $locale = 'ar', ?string $timezone = null): ?string
    {
        if (self::currentShiftEnd($branch, $timezone) !== null) {
            return null;
        }
        $timezone ??= ($branch->relationLoaded('store') ? $branch->store?->timezone : null)
            ?? config('wasla.default_timezone');
        $now = now($timezone);
        $next = null;
        foreach ($branch->schedules->where('is_closed', false) as $row) {
            foreach ([0, 1] as $daysAhead) {
                $day = $now->copy()->addDays($daysAhead);
                if ((int) $row->day_of_week !== (int) $day->dayOfWeek) {
                    continue;
                }
                $opens = $day->copy()->setTimeFromTimeString((string) $row->opens_at);
                if ($opens->greaterThan($now) && ($next === null || $opens->lessThan($next))) {
                    $next = $opens;
                }
            }
        }

        return $next === null ? null : self::formatTime($next->format('H:i'), $locale);
    }

    /** The end of the shift the branch is in right now, or null when closed. */
    private static function currentShiftEnd(Branch $branch, ?string $timezone = null): ?CarbonInterface
    {
        // The caller (Store::isOpenNow) passes the store's timezone so this
        // never lazy-loads branch->store (a LazyLoadingViolation outside
        // production, an N+1 inside it).
        $timezone ??= ($branch->relationLoaded('store') ? $branch->store?->timezone : null)
            ?? config('wasla.default_timezone');
        $now = now($timezone);

        foreach ($branch->schedules->where('is_closed', false) as $row) {
            // Today's shift, plus yesterday's shift if it runs past midnight
            // (Friday 20:00–02:00 is still open at Saturday 01:00).
            foreach ([0, 1] as $daysAgo) {
                $day = $now->copy()->subDays($daysAgo);
                if ((int) $row->day_of_week !== (int) $day->dayOfWeek) {
                    continue;
                }

                $opens = $day->copy()->setTimeFromTimeString((string) $row->opens_at);
                $closes = $day->copy()->setTimeFromTimeString((string) $row->closes_at);

                // A shift ending past midnight closes on the following day.
                if ($closes->lessThanOrEqualTo($opens)) {
                    $closes = $closes->addDay();
                } elseif ($daysAgo === 1) {
                    continue; // yesterday's shift ended yesterday
                }

                if ($now->betweenIncluded($opens, $closes)) {
                    return $closes;
                }
            }
        }

        return null;
    }
}
