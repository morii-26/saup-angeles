/// Non-web fallback. The dashboards only run on the web.
Future<void> openDownload(String url, String filename) async {
  throw UnsupportedError('Downloading a backup is only available on the web.');
}
