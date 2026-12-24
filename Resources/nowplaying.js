// Reads and controls the system "Now Playing" item (Chrome, Spotify, Music and so on).
// macOS 15.4 and later answer only Apple-signed programs, so NotchDeck runs this through osascript.
//   watch        print one JSON line per second
//   send N       2 play/pause, 4 next, 5 previous
//   seek SECONDS
ObjC.import('Foundation');

function run(argv) {
  $.NSBundle.bundleWithPath('/System/Library/PrivateFrameworks/MediaRemote.framework/').load;
  if (argv[0] === 'send') {
    ObjC.bindFunction('MRMediaRemoteSendCommand', ['bool', ['int', 'id']]);
    return String($.MRMediaRemoteSendCommand(parseInt(argv[1], 10), $()));
  }
  if (argv[0] === 'seek') {
    ObjC.bindFunction('MRMediaRemoteSetElapsedTime', ['void', ['double']]);
    $.MRMediaRemoteSetElapsedTime(parseFloat(argv[1]));
    return 'ok';
  }
  const out = $.NSFileHandle.fileHandleWithStandardOutput;
  // The bridge leaks a little on each pass, so stop after a while. NotchDeck starts a new one.
  for (let i = 0; i < 1200; i++) {
    const line = $.NSString.alloc.initWithUTF8String(JSON.stringify(read()) + '\n');
    if (!out.writeDataError(line.dataUsingEncoding(4), null)) return;
    $.NSThread.sleepForTimeInterval(1);
  }
}

function read() {
  const R = $.NSClassFromString('MRNowPlayingRequest');
  const item = R.localNowPlayingItem;
  if (item.isNil()) return {};
  const info = item.nowPlayingInfo;
  if (info.isNil()) return {};
  const get = (k) => {
    const v = info.valueForKey('kMRMediaRemoteNowPlayingInfo' + k);
    return v.isNil() ? null : v;
  };
  const plain = (k) => { const v = get(k); return v ? ObjC.unwrap(v) : null; };
  const path = R.localNowPlayingPlayerPath;
  const client = path.isNil() ? null : path.client;
  const stamp = get('Timestamp');
  return {
    title: plain('Title'), artist: plain('Artist'), album: plain('Album'),
    duration: plain('Duration'), elapsed: plain('ElapsedTime'),
    timestamp: stamp ? stamp.timeIntervalSince1970 : null,
    playing: !!R.localIsPlaying,
    bundle: client && !client.isNil() ? ObjC.unwrap(client.bundleIdentifier) : null,
    parent: client && !client.isNil() && !client.parentApplicationBundleIdentifier.isNil()
      ? ObjC.unwrap(client.parentApplicationBundleIdentifier) : null,
  };
}
