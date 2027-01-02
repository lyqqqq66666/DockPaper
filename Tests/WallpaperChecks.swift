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
    // As in the movie exporter, embed the same assets for origin-clean pixel reads.
    let images = try ["cat", "lids", "foreleg"].map {
      try "data:image/png;base64," + Data(contentsOf: url.deletingLastPathComponent()
        .appendingPathComponent($0 + ".png")).base64EncodedString()
    }
    let ok: Bool = try await withCheckedThrowingContinuation { continuation in
      view.callAsyncJavaScript(
        """
        await Promise.all([cat.decode(),lids.decode(),foreleg.decode()]);
        [cat.src,lids.src,foreleg.src] = images;
        await Promise.all([cat.decode(),lids.decode(),foreleg.decode()]);
        for(const purple of [false,true]){
          for(const playing of [true,false]){
            sync({active:true,x:200,y:400,z:1,show:true,motion:false,purple,track:{title:'测试'.repeat(40),artist:'Artist',position:50,duration:150,playing}});
            if(document.body.classList.contains('violet')!==purple || speed!==Number(playing))return false;
            for(const t of [2.33,2.53,2.86,4.6,7.25,28.86,29.39,30.4])render(t,false);
          }
        }
        render(0,true);
        const pixels = () => g.getImageData(0,0,1600,1000).data;
        const first = pixels();
        function diff(a, b) {
          let count = 0;
          for(let i=0; i<a.length; i++)if(Math.abs(a[i]-b[i])>2)count++;
          return count;
        }
        render(4,true);
        if (diff(first,pixels())<1000) throw Error("frozen export");
        render(10,true);
        const seam = diff(first,pixels());
        if (seam) throw Error("export seam "+seam);
        // Compare the same artwork composited as a single frame and as desktop layers.
        // Quantization at translucent edges may differ by a few channel values.
        await prepareFur();
        if (!(fur instanceof ImageBitmap)) throw Error("desktop texture missing");
        const flat = document.createElement("canvas"), d = devicePixelRatio;
        flat.width = canvas.width = 1100*d;
        flat.height = canvas.height = 850*d;
        const out = flat.getContext("2d");
        g.setTransform(d,0,0,d,0,0);
        for (const [t,x,z] of [[0,275,1],[2.5,275,1],[4.54,275,1],[7.25,350.25,0.78],[8.46,210.3,1.1]]) {
          const y = 255;
          const opts = {x,y,z,show:true,active:true,motion:false,track:{title:"Test",artist:"Artist",playing:true}};
          sync(opts);
          angle = t;
          render(t,false,x,y,z,true,true);
          render(t,false,x,y,z);
          out.clearRect(0,0,flat.width,flat.height);
          for (const {c} of layers) out.drawImage(c,Math.round(parseFloat(c.style.left)*d),Math.round(parseFloat(c.style.top)*d));
          const a = g.getImageData(0,0,flat.width,flat.height).data;
          const b = out.getImageData(0,0,flat.width,flat.height).data;
          let bad=0;
          for(let i=0;i<a.length;i+=4) {
            if(Math.abs(a[i+3]-b[i+3])>8 || (a[i+3]>80 &&
              Math.max(Math.abs(a[i]-b[i]),Math.abs(a[i+1]-b[i+1]),Math.abs(a[i+2]-b[i+2]))>12)) bad++;
          }
          if(bad > 200*d*d) throw Error("layer mismatch at "+t+": "+bad);
          if(pet.c.width*pet.c.height >= flat.width*flat.height/2) throw Error("oversize animation");
        }
        canvas.width=1600;canvas.height=1000;
        const opts = {x:200,y:375,z:1,show:true,active:true,motion:true,track:{status:"Test"}};
        sync(opts);
        if(!timer)throw Error("no timer");
        sync({...opts,active:false});
        if(timer || document.querySelector("#bg").style.animationPlayState!=="paused")throw Error("background activity");
        sync({...opts,show:false});
        if(timer || layers.some(l=>!l.c.hidden))throw Error("hidden player");
        sync({...opts,motion:false});
        if(timer || layers.some(l=>l.c.hidden))throw Error("still player");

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
        """, arguments: ["images": images], in: nil, in: .page
      ) { result in continuation.resume(with: result.map { $0 as? Bool == true }) }
    }
    precondition(ok)
    print("Wallpaper WebKit, loop, Music script and layout checks passed.")
  }
}
