# IF YOU NEED SPACE — read this first

**Short version:** the songs OpenSong downloads from YouTube are stored about **3× bigger than they
need to be**. You can get roughly **2.4 GB back** (as of Dec 2026) without losing any sound quality,
*if you do it the right way* (re-fetch — see below). Don't just squeeze the files smaller.

Decided 2026-12-15: left as-is for now on purpose. Nothing is broken; this is only about disk space.

---

## What's going on

- YouTube's best audio for a song is an **Opus stream at ~135 kbps**. (It also offers an **AAC
  stream at ~129 kbps**.)
- OpenSong downloads the Opus stream and **re-encodes it to AAC at maximum quality**, which comes out
  around **400 kbps** (library labels like "AAC 411").
- That bigger file holds **no more detail** than the 135 kbps source — it can't. It's just bigger,
  and it went through one extra (inaudible at that bitrate) lossy conversion.

| | Sound | Apple Music uploads | Space (~330 downloads, Dec 2026) |
|---|---|---|---|
| **Now** — Opus → ~400k AAC | = source, tiny extra loss | ✅ work | ~3.8 GB |
| **Fix A** — YouTube's AAC stream, copied untouched | = source, no extra loss | ✅ work | ~1.3 GB |
| Fix B — YouTube's Opus stream, untouched | fractionally best | ❌ Apple Music rejects Opus | ~1.3 GB |

Imported songs (your own files) are stored as the exact originals and are **not** affected.

## Do this, not that

- ✅ **Re-fetch** the downloads from YouTube's AAC stream (Fix A). Bit-for-bit YouTube's file, a third
  of the size, everything keeps working (tags, art, player, "Add to Apple Music", Walkman).
- ❌ **Don't shrink the existing files** by converting them to a lower bitrate. That's a *second*
  lossy conversion on top of the first: a ~130k file squeezed out of the ~400k one is measurably worse
  than YouTube's own ~129k AAC. (Converting down to ~256k would be practically lossless, but only
  saves about a third, not two thirds.)

## Why re-fetching is easy: the app remembers where every download came from

- The database records the exact YouTube video for each download: table `wish_item`, column
  `chosenURL`, linked to the library file by `wish_item.assetID = audio_asset.id`.
- In Dec 2026 that covered **~316 of 330** downloads. The other **~14** have no recorded source — for
  those, either leave them or convert them down to ~256k.
- Nothing in the audio file itself says it's oversized — it honestly reads "AAC ~400 kbps", and the
  app's spectral quality check won't flag it (Opus keeps nearly the full frequency range). Only the
  database knows.

Database: `~/Library/Application Support/OpenSong/library.sqlite`

```sql
-- Downloads, how big they are, and whether we know their source video
SELECT count(*), round(sum(a.sizeBytes)/1e9, 2) AS gb,
       sum(w.chosenURL LIKE '%youtu%') AS refetchable
FROM audio_asset a LEFT JOIN wish_item w ON w.assetID = a.id
WHERE a.source = 'downloaded';
```

## How to do it (ask Claude: "do the IFYOUNEEDSPACE fix")

1. **New downloads:** in `Sources/OpenSongCore/YouTubeSource.swift`, `YtDlpSource.download`, change
   `"-f", "bestaudio"` to `"-f", "bestaudio[ext=m4a]/bestaudio"`. yt-dlp then takes format 140 (AAC)
   and the `-x --audio-format m4a` step only remuxes it ("Not converting audio … already in target
   format"). Tested 2026-12-15: a 4:15 song came out AAC 128k, 4.1 MB, versus 407k for the stored copy.
   (The Review screen's quality label already reads this AAC stream, so labels will then match.)
2. **Existing downloads:** for each one with a `chosenURL`, re-download with the command above and
   replace the master **in place** (same asset id, so playlists, album positions and the Walkman pin
   are untouched — the importer's `replacing:` path already does this). Re-tag and re-embed art as
   the normal download path does. Mark device copies stale afterwards so the Walkman gets the new
   files on the next sync (`invalidateDeviceTracks`).
3. Watch for YouTube having removed a video since — skip those, don't delete the existing file.
