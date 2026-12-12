const protectedReadingFormat = 'rich_html_v1';
const protectedReadingLocalHost = 'jmc-dev.local';
const protectedReadingProductionHost = 'jmcstudyhub.com';
const protectedReadingFormatHeader = 'X-JMC-Reading-Format';
const protectedReadingImageHeader = 'X-JMC-Reading-Image';
const maxProtectedImageBytes = 2 * 1024 * 1024;
const maxProtectedImageEncodedLength = ((maxProtectedImageBytes + 2) ~/ 3) * 4;

final _readingImageKey = RegExp(r'^[A-Za-z0-9_-]{1,128}$');
final _readingLessonPath = RegExp(r'^/wp-json/jmc-mobile/v1/lessons/[0-9]+$');

bool isProtectedReadingImageKey(String value) =>
    _readingImageKey.stringMatch(value) == value;

bool isProtectedReadingLessonPath(String value) =>
    _readingLessonPath.stringMatch(value) == value;
