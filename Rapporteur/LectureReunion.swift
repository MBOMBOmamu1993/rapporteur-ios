import CoreGraphics
import Foundation

/// La réunion du panneau, LUE pour le compte rendu (1.1.19).
///
/// Le propriétaire, 05/12/2026 : « lance le travail des applications android et iphone », puis
/// « uniquement pour des réunions en ligne ouvertes dans l'application Rapporteur, et non en salle
/// ni relecture ». Les noms et les chiffres ne sont pas dans le son : ils sont écrits sur les
/// diapositives que la réunion montre. Une page ne voit pas l'écran d'un iPhone ; l'application,
/// elle, peut photographier SON panneau — la réunion web ouverte chez elle, rien d'autre du
/// téléphone, aucune autre application : ce n'est pas un enregistrement de l'écran (ni ReplayKit,
/// ni autorisation de plus).
///
/// L'application ne décide de rien. La salle (js/ecran-lu.js du site, `suivreParPrises`) demande
/// un regard toutes les deux secondes : on photographie le panneau, on garde l'image, et l'on rend
/// une grille de luminances — de quoi juger si l'écran a changé. La salle ne redemande l'image
/// entière que de l'écran qu'elle garde ; elle part avec l'enregistrement et s'efface avec lui.
///
/// Ce fichier ne porte que le calcul — ni vue ni réseau : le banc `tests/main.swift` l'essaie tel quel.
enum LectureReunion {
    /// La grille que la salle attend (`GRILLE` de js/ecran-lu.js) : une luminance par case.
    static let largeurGrille = 96
    static let hauteurGrille = 54
    /// Le grand côté de l'image rendue à la salle, en points d'image.
    static let coteMax: Double = 1280
    /// Au-delà, l'image n'est pas rendue : la salle n'accepte pas plus de deux mégaoctets.
    static let poidsMax = 2 * 1024 * 1024

    /// La salle affichée est-elle celle des réunions EN LIGNE (« …/enregistrer?mode=ligne ») ?
    /// En salle comme en relecture, aucune image n'est prise — quoi que demande la page.
    static func salleEnLigne(_ url: URL?) -> Bool {
        guard let url = url, url.path.hasSuffix("/enregistrer"),
              let elements = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems else { return false }
        return elements.contains { $0.name == "mode" && $0.value == "ligne" }
    }

    /// La largeur à demander à la vue web, en points d'écran, pour que l'image — `echelle` points
    /// d'image par point d'écran — n'ait pas de côté plus grand que `coteMax`.
    static func largeurDePrise(largeur: Double, hauteur: Double, echelle: Double) -> Double {
        let grand = max(largeur, hauteur) * max(1, echelle)
        guard largeur > 0, grand > coteMax else { return largeur }
        return largeur * coteMax / grand
    }

    /// La grille de luminances d'une image : `largeurGrille` × `hauteurGrille` octets, ligne à
    /// ligne depuis le HAUT de l'image, comme la salle la lit.
    static func grille(de image: CGImage) -> Data? {
        var octets = [UInt8](repeating: 0, count: largeurGrille * hauteurGrille)
        let faite: Bool = octets.withUnsafeMutableBytes { tampon -> Bool in
            guard let contexte = CGContext(data: tampon.baseAddress, width: largeurGrille, height: hauteurGrille,
                                           bitsPerComponent: 8, bytesPerRow: largeurGrille,
                                           space: CGColorSpaceCreateDeviceGray(),
                                           bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            contexte.interpolationQuality = .medium
            contexte.draw(image, in: CGRect(x: 0, y: 0, width: largeurGrille, height: hauteurGrille))
            return true
        }
        return faite ? Data(octets) : nil
    }

    /// La moyenne d'une grille — pour les bancs : sombre ou claire, d'un coup d'œil.
    static func moyenne(_ grille: Data) -> Int {
        guard !grille.isEmpty else { return 0 }
        return grille.reduce(0) { $0 + Int($1) } / grille.count
    }
}
