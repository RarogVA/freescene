final _camera = RegExp(
  r'(?:^|[^\p{L}\p{N}])(?:(?:hd|hq|pd)[\s._-]*)?'
  r'(?:cam(?:[\s._-]?(?:rip|print|copy|recording))?|ts(?:[\s._-]?rip)?|t[.\-]s|tele[\s._-]?sync|screen(?:[\s._-]?(?:rip|copy|recording|cam))?|экранк[аиу]|экранная[\s._-]запись|снято[\s._-]с[\s._-]экрана|камрип|телесин[кх])'
  r'(?=$|[^\p{L}\p{N}]|(?:360|480|720|1080|2160)[piр])',
  caseSensitive: false,
  unicode: true,
);
String _words(String s) => s
    .toLowerCase()
    .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ')
    .trim();

/// Identifies explicit camera release markers in a caption or video filename.
/// Official titles may contain words such as “Cam” or “Screen”. A trailing
/// .ts denotes the MPEG transport stream container, not a telesync release.
bool screenCopy(String caption, [Iterable<String> titles = const []]) {
  var text = caption.trim().replaceFirst(
    RegExp(r'\.ts(?:[?#].*)?$', caseSensitive: false),
    '',
  );
  if (!_camera.hasMatch(text)) return false;
  // Do not mistake a title such as “The Blue Screen” for a release tag.
  final removed = <String>{};
  for (final title in titles) {
    if (title.isEmpty || !_camera.hasMatch(title)) continue;
    final phrase = _words(title);
    final words = ' ${_words(text)} ';
    if (removed.add(phrase) && words.contains(' $phrase ')) {
      text = words.replaceFirst(' $phrase ', ' ');
    }
  }
  return _camera.hasMatch(text);
}
