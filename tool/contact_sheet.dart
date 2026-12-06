// Places images side by side, scaled to one height, for previews and the
// README banner.
//
// dart run tool/contact_sheet.dart <out.png> <height> <image>...
import 'dart:io';

import 'package:image/image.dart' as img;

void main(List<String> args) {
  if (args.length < 3) {
    stderr.writeln('usage: contact_sheet.dart <out.png> <height> <image>...');
    exit(64);
  }
  final height = int.parse(args[1]);
  final gap = (height * 0.03).round();
  final images = [
    for (final path in args.skip(2))
      img.copyResize(
        img.decodePng(File(path).readAsBytesSync())!,
        height: height,
        interpolation: img.Interpolation.average,
      ),
  ];
  final width =
      images.fold<int>(0, (w, i) => w + i.width) + gap * (images.length - 1);
  final sheet = img.Image(width: width, height: height, numChannels: 4);
  var x = 0;
  for (final image in images) {
    img.compositeImage(sheet, image, dstX: x, dstY: 0);
    x += image.width + gap;
  }
  File(args[0]).writeAsBytesSync(img.encodePng(sheet));
}
