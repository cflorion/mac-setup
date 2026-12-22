// Safari's download folder, read and set without opening its settings.
//   osascript -l JavaScript macos/safari-downloads.js          print the folder Safari uses
//   osascript -l JavaScript macos/safari-downloads.js FOLDER   make Safari download there
// Safari keeps the folder as a bookmark (not a path) in the preferences of its
// helper, SandboxBroker. They are outside Safari's own container, so no Full Disk
// Access is needed. Undocumented: seen on macOS 27.3 (mac-mat, 2026-12-22).
ObjC.import('Foundation');

function run(argv) {
  const prefs = $.NSUserDefaults.alloc.initWithSuiteName('com.apple.Safari.SandboxBroker');
  if (argv.length) {
    const folder = $.NSURL.fileURLWithPathIsDirectory(argv[0], true);
    const bookmark = folder.bookmarkDataWithOptionsIncludingResourceValuesForKeysRelativeToURLError(0, $(), $(), null);
    if (bookmark.isNil()) throw new Error('no bookmark for ' + argv[0]);
    prefs.setObjectForKey(bookmark, 'DownloadLocation');
    prefs.setBoolForKey(false, 'AlwaysPromptForDownloadFolder');
    prefs.synchronize;
  }
  if (prefs.boolForKey('AlwaysPromptForDownloadFolder')) return 'ask';
  const saved = prefs.dataForKey('DownloadLocation');
  if (saved.isNil()) return 'default';
  // 256 | 512: never show a window, never mount a disk.
  const url = $.NSURL.URLByResolvingBookmarkDataOptionsRelativeToURLBookmarkDataIsStaleError(saved, 256 | 512, $(), null, null);
  return url.isNil() ? 'unknown' : url.path.js;
}
