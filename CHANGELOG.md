## 0.1.0

- First release of `app_store_screenshots`, installed as the `storeshots`
  command (also available as `app_store_screenshots`).
- `storeshots init` writes an example `screenshots.yaml` and example screens.
- `storeshots build` renders `output/<lang>/<size>/NN.png` with `--lang`,
  `--size`, `--config` and `--output` options.
- Built-in sizes: iPhone 6.9", iPhone 6.5", iPad 13" and Google Play phone;
  custom sizes in the config.
- Solid and linear-gradient backgrounds, configurable title and subtitle
  fonts (any TrueType `.ttf`), colors and sizes, per-screen style overrides.
- Generic device frames for iPhone, Android and iPad, or no frame.
- Captions wrap into balanced lines and shrink to fit; screens of one set
  keep their devices aligned.
- Output PNGs are opaque RGB, as App Store Connect requires.
