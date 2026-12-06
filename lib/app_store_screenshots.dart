/// Generates App Store and Google Play screenshot images from app
/// screenshots: a caption on a colored background above a device frame.
library;

export 'src/builder.dart' show BuildResult, BuildTask, planBuild, runBuild;
export 'src/canvas.dart' show Canvas, Rect;
export 'src/color.dart' show Rgba;
export 'src/config.dart';
export 'src/init.dart' show ExampleScreens, exampleConfig, runInit;
export 'src/renderer.dart' show FontCache, RenderJob, render;
export 'src/sizes.dart';
export 'src/ttf.dart' show GlyphBitmap, TtfFont;
