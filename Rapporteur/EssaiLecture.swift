#if DEBUG
import UIKit
import WebKit

/// Banc de DÉBOGAGE de la lecture de la réunion (1.1.19) — absent de toute construction publiée.
///
/// La question qu'aucune lecture de code ne tranche : la photo d'une vue web (`takeSnapshot`)
/// prend-elle une VIDÉO ? Dans Teams, Zoom ou Meet, l'écran partagé arrive ainsi — un flux joué
/// par un élément <video>. Lancée avec `-essaiLecture 1` (le workflow « Construire », dans
/// l'iPhone simulé), l'application pose une vue web d'essai, la photographie par le MÊME geste
/// que le panneau (`PanneauReunion.prendre`), et écrit au journal ce qu'elle a vu :
///
///     LECTURE essai page  moyenne=…  → du texte sur fond sombre : une grille sombre ;
///     LECTURE essai video moyenne=…  → une diapositive claire jouée EN VIDÉO sur une page
///                                      noire : claire si la vidéo est dans la photo, noire sinon.
///
/// Le verdict s'écrit au journal ET dans un fichier du conteneur (`Library/Caches/essai-lecture.txt`) :
/// le journal du simulateur d'iOS 27 ne rend plus le texte des messages (« compose failure »), et le
/// workflow ne pouvait plus y lire les deux lignes.
enum EssaiLecture {
    static var demande: Bool { ProcessInfo.processInfo.arguments.contains("-essaiLecture") }

    private static var vue: WKWebView?

    private static var fichier: URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent("essai-lecture.txt")
    }

    private static func noter(_ ligne: String) {
        NSLog("%@", ligne)
        guard let fichier = fichier else { return }
        let deja = (try? String(contentsOf: fichier, encoding: .utf8)) ?? ""
        try? (deja + ligne + "\n").write(to: fichier, atomically: true, encoding: .utf8)
    }

    static func lancer(dans hote: UIView) {
        if let fichier = fichier { try? FileManager.default.removeItem(at: fichier) }
        let configuration = WKWebViewConfiguration()
        configuration.allowsInlineMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = []
        let vue = WKWebView(frame: CGRect(x: 0, y: 90, width: 330, height: 420), configuration: configuration)
        hote.addSubview(vue)
        self.vue = vue
        vue.loadHTMLString(page, baseURL: nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { prendre("page") }
        DispatchQueue.main.asyncAfter(deadline: .now() + 13) { prendre("video") }
    }

    private static func prendre(_ nom: String) {
        guard let vue = vue else { return }
        PanneauReunion.prendre(vue) { image in
            guard let image = image, let points = image.cgImage,
                  let grille = LectureReunion.grille(de: points) else {
                noter("LECTURE essai \(nom) ECHEC image absente")
                return
            }
            let jpeg = image.jpegData(compressionQuality: 0.6)?.count ?? 0
            noter("LECTURE essai \(nom) moyenne=\(LectureReunion.moyenne(grille)) image=\(points.width)x\(points.height) jpeg=\(jpeg) FIN")
        }
    }

    /// La réunion d'essai : huit secondes de texte sur fond bleu sombre, puis une diapositive
    /// claire jouée en vidéo (une toile dessinée, son flux dans un élément <video>) sur fond noir.
    private static let page = """
    <!doctype html><html><head><meta charset="utf-8">
    <meta name="viewport" content="width=device-width, initial-scale=1">
    <style>
    html, body { margin: 0; height: 100%; background: #000; font-family: -apple-system, sans-serif; }
    #scene { position: fixed; top: 0; left: 0; right: 0; bottom: 0; padding: 24px 18px; box-sizing: border-box; background: #103a5c; color: #fff; }
    #partage { position: fixed; top: 0; left: 0; width: 100%; height: 100%; object-fit: fill; display: none; background: #000; }
    h1 { font-size: 22px; margin: 0 0 10px; }
    </style></head><body>
    <div id="scene"><h1>Diapositive 1</h1><p>Zone A11 — 104 séances — 76 %</p><p>Zone B12 — 117 séances — 85 %</p></div>
    <video id="partage" muted playsinline autoplay></video>
    <script>
    setTimeout(function () {
      var toile = document.createElement("canvas");
      toile.width = 660; toile.height = 840;
      var p = toile.getContext("2d");
      var tic = 0;
      function dessiner() {
        p.fillStyle = "#f2e9d0"; p.fillRect(0, 0, toile.width, toile.height);
        p.fillStyle = "#141413"; p.font = "bold 40px sans-serif"; p.fillText("Diapositive 2", 30, 80);
        p.font = "28px sans-serif"; p.fillText("Zone C22 — 130 séances — 93 %", 30, 160);
        p.fillStyle = (tic++ % 2) ? "#f2e9d0" : "#eee4c8"; p.fillRect(0, toile.height - 4, 4, 4);
      }
      dessiner();
      setInterval(dessiner, 400);
      var video = document.getElementById("partage");
      video.srcObject = toile.captureStream(10);
      video.style.display = "block";
      document.getElementById("scene").style.display = "none";
      var lecture = video.play();
      if (lecture && lecture.catch) { lecture.catch(function () {}); }
    }, 8000);
    </script></body></html>
    """
}
#endif
