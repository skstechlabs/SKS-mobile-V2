# Landing the mini-player / queue-strip / chakra-meta edits

Four files carried uncommitted edits from the previous step. This note records
the review of those edits and the verification run that landed them.

## What the edits do

| File | Change |
| --- | --- |
| `lib/core/widgets/bottom_chrome.dart` | Adds `miniAudioPlayerHeight(context)` plus the four type metrics it derives from (`kMiniAudioPlayerTitleFontSize`, `kMiniAudioPlayerArtistFontSize`, `kMiniAudioPlayerLineHeight`, `kMiniAudioPlayerProgressHeight`). The old `kMiniAudioPlayerHeight` stays as the 64lp floor, so nothing moves at 1.0x text scale. `bottomChromeHeight` reserves the derived height instead of the constant. |
| `lib/core/widgets/mini_audio_player.dart` | The plate's `Container.height` reads the same function, and the title/artist `TextStyle`s read the shared font sizes with an explicit `height: 1.25` — which is what makes the derivation exact (the bundled Inter font otherwise lays a line out at ~1.45x, the 10lp overflow measured at font_scale 2.0). |
| `lib/features/audio/now_playing_screen.dart` | The queue strip's `Flexible` now wraps a `LayoutBuilder` that drops the strip when `constraints.maxHeight` is below `_queueStripContentHeight()`. `Flexible` alone only capped the box; the strip's own `Column` still laid out at its natural height inside it. The strip's height is split into `_queueRailHeight()` (thumbnail + caption, floored at `_queueStripMinHeight`) and `_queueStripContentHeight()` (heading + gap + rail), and the "UP NEXT" heading's font size, line height and bottom gap became the constants both halves read. |
| `lib/features/chakras/chakra_detail_page.dart` | The three 2-up meta rows are wrapped in `IntrinsicHeight` with `CrossAxisAlignment.stretch`, so the two cards in a row stay the same height once one value wraps. Task 30.4 had removed the `maxLines`/ellipsis that used to keep every card one line tall. |

## Review outcome

Complete as found; nothing half-done, nothing reverted.

- `dart:math` is already imported in `bottom_chrome.dart` (`math.max` on the floor).
- `mini_audio_player.dart` already imports `bottom_chrome.dart`, so the shared
  constants resolve.
- The plate's `Column(mainAxisSize: .min)` sits inside a fixed-height
  `Container`, so its `Expanded` controls row still gets a bounded box as the
  height grows.
- `grep -rn 'kMiniAudioPlayerHeight\|miniAudioPlayerHeight' lib test` found no
  other consumer left on the bare constant. The one test reference
  (`test/core/widgets/main_scaffold_test.dart:1153`) asserts the chrome grows by
  `kMiniAudioPlayerHeight`, which still holds: at the default text scale
  `miniAudioPlayerHeight()` returns exactly the 64lp floor.
- `_metaCard`'s `Column` uses the default `mainAxisSize.max`, so it fills the
  stretched height rather than fighting it.

## Commands run

```
flutter analyze        # 293 issues found (baseline: 298)
flutter test           # +2107 ~1 -2
```

`flutter analyze` — no new issues. Comparing per file and per rule (raw line
numbers drift, because three commits already landed on this branch after the
baseline was taken at 739838a):

```
for f in analyze-baseline analyze-after; do
  grep -E "^ +(info|warning|error) •" $f.txt \
    | awk -F' • ' '{split($3,p,":"); print p[1]" • "$4}' \
    | sort | uniq -c > /tmp/$f-byfile.txt
done
diff /tmp/analyze-baseline-byfile.txt /tmp/analyze-after-byfile.txt
```

The only two lines that differ are both reductions, from the earlier commits on
this branch: `prefer_const_constructors` in `guruji_connect_page.dart` 67 → 64
and in `day_video_screen.dart` 4 → 2. No issue category appears that the
baseline did not already have.

`flutter test` — 2107 passing, 1 skipped, 2 failing. The failure count did not
grow, and the two are the same pre-existing, out-of-scope ones named in
`test-baseline.txt`:

- `test/audit/protected_asset_preservation_test.dart` (fails at load)
- `test/widget_test.dart: Counter increments smoke test`

(The passing count is 2107 against the baseline file's 1852 because that
baseline was captured at 739838a, before this branch's three commits added
tests.)
