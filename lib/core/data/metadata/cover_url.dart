/// Cover links carry their size in the address; ask each host for 1000x1000.
String highResCover(String url) {
  if (url.contains('dzcdn.net')) {
    return url.replaceFirst(RegExp(r'/\d+x\d+(?=[-.])'), '/1000x1000');
  }
  if (url.contains('api.deezer.com')) {
    return url.replaceFirst(RegExp(r'size=(small|medium|big)'), 'size=xl');
  }
  if (url.contains('googleusercontent.com') || url.contains('ggpht.com')) {
    return url
        .replaceFirst(RegExp(r'=w\d+-h\d+'), '=w1000-h1000')
        .replaceFirst(RegExp(r'=s\d+'), '=s1000');
  }
  if (url.contains('mzstatic.com')) {
    return url.replaceFirst(RegExp(r'\d+x\d+bb'), '1000x1000bb');
  }
  return url;
}

bool isVideoFrame(String url) => url.contains('ytimg.com');
