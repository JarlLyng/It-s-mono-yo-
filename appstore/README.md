# App Store screenshots

One folder per release, one file per slot. The Mac slot is `mac-hidpi`, 2880 × 1800.

- **The raw captures** are window captures of the Release build in dark mode, 900 × 640 pt at 2×, with no pointer. The sample data is a generated pack of stereo WAV and AIFF files with mixed rates and depths:
  - `raw/1-files.png`: the list, with 60 files added as a folder;
  - `raw/2-settings.png`: the output settings, with the output folder chosen;
  - `raw/3-converting.png`: the batch in progress, with the same pack cloned into ten subfolders (600 files);
  - the last shot is the site's own `website/assets/captures/tour-3-done.png`, so that capture lives in one place.
- **`manifest.json`** sets the captions, sublines, stickers, the order and the look:
  - the light poster style from #121: ground `#F7F7F3`, lime `#D0FF00` as the haze and the chip;
  - centred heavy headlines, the whole window at `shot_scale` 0.7.
- **`next/`** is the set the manifest produces for the next version. Rename it to the version number when that version ships, and delete `1.4.5/` then. The README's picture points at `1.4.5/` until then.

The posters are composed from `manifest.json` with IAMJARL's shared screenshot tool, which isn't part of this repo:

```
appstore_screenshots.py batch appstore/manifest.json
```

The manifest records every input and caption, so the set can be rebuilt from it.

**Text rules.** Captions, sublines and stickers are public copy, so they follow the house voice: no em-dashes, no hype, and pay-once framing. A sticker names only something the shipped build does. When a new set replaces an old one, delete the old folder. Git history keeps it.
