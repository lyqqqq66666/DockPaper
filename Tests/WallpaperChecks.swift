import AppKit
import WebKit

@main @MainActor
struct WallpaperChecks {
  static func main() async throws {
    _ = NSApplication.shared
    for a in [MusicAction.read, .toggle, .previous, .next, .seek(0.55)] {
      var err: NSDictionary?
      let script = NSAppleScript(source: MusicBridge.script(a, lastID: "ABC123"))
      precondition(script?.compileAndReturnError(&err) == true, String(describing: err))
    }
    precondition(MusicAction.seek(-2).command.hasSuffix(" 0.0"))
    precondition(MusicAction.seek(2).command.hasSuffix(" 1.0"))
    for (w, h) in [(1024, 768), (1440, 900), (900, 1440), (3840, 2160), (3440, 1440)] {
      let frame = CGRect(x: -100, y: 200, width: w, height: h)
      for compact in [false, true] {
        for pos in [-1.0, 0.5, 1.5] {
          let layout = PaperLayout(size: frame.size, compact: compact, position: pos)
          precondition(frame.contains(layout.controls(frame)))
          precondition(layout.x + 525 * layout.z <= frame.width * 0.87)
          precondition(layout.y + 302 * layout.z < frame.height * 0.85)
        }
      }
    }
    let view = WKWebView(frame: CGRect(x: 0, y: 0, width: 1440, height: 900))
    let url = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent(
      "Wallpaper/index.html")
    view.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
    for _ in 0..<200 {
      try await Task.sleep(for: .milliseconds(50))
      if !view.isLoading { break }
    }
    let ok: Bool = try await withCheckedThrowingContinuation { continuation in
      view.callAsyncJavaScript(
        """
        await Promise.all([cat.decode(),lids.decode(),foreleg.decode()]);
        for(const purple of [false,true]){
          for(const playing of [true,false]){
            sync({active:true,x:200,y:400,z:1,show:true,motion:false,purple,track:{title:'测试'.repeat(40),artist:'Artist',position:50,duration:150,playing}});
            if(document.body.classList.contains('violet')!==purple || speed!==Number(playing))return false;
            for(const t of [2.33,2.53,2.86,4.6,7.25,28.86,29.39,30.4])render(t,false);
          }
        }
        render(0,true);render(10,true);
        // Sample the former grooming interval. Both paw layers stay anchored.
        const draw = g.drawImage;
        const posesSeen = new Set();
        g.drawImage = function(image,...args){
          if(image===foreleg)posesSeen.add(this.getTransform().toString());
          return draw.call(this,image,...args);
        };
        try {
          for(const t of [0,27.9,28.3,28.86,29.39,30.2,31])render(t,false);
        } finally {g.drawImage=draw;}
        if(posesSeen.size!==1)return false;
        return foreleg.naturalWidth>0 && cat.naturalWidth>0 && lids.naturalWidth===1536 && Math.abs(pose(0,3)-pose(10,3))<1e-6;
        """, arguments: [:], in: nil, in: .page
      ) { result in continuation.resume(with: result.map { $0 as? Bool == true }) }
    }
    precondition(ok)
    print("Wallpaper WebKit, loop, Music script and layout checks passed.")
  }
}
