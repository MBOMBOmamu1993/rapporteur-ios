import UIKit
import WebKit

/// Un WKWebView plein écran qui charge lerapporteur.com/mobile — l'accueil de
/// l'application, le même que sur Android : un bouton micro au centre.
///
/// Ce que la vue web ne fait PAS elle-même, et que ce contrôleur décide :
///  - la connexion utilise exclusivement le code courriel de Rapporteur ;
///  - Turnstile reste dans son cadre web, sans ouvrir Safari ;
///  - version App Store : tarifs et caisses ne se chargent jamais (règle 3.1.1),
///    le site les masque déjà — ceci est la ceinture et les bretelles ;
///  - les autres sites s'ouvrent dans Safari ; hors connexion, un écran local ;
///  - une réunion en ligne tenue sur ce téléphone s'ouvre DANS l'application,
///    dans le panneau du haut (`PanneauReunion`), la salle restant dessous.
final class ControleurPrincipal: UIViewController, WKNavigationDelegate, WKUIDelegate {

    static let site = URL(string: "https://lerapporteur.com")!
    private static let hotes: Set<String> = ["lerapporteur.com", "www.lerapporteur.com"]

    private var toile: WKWebView!
    private let pont = Pont()
    private let panneau = PanneauReunion(frame: .zero)
    private var toileEnHaut: NSLayoutConstraint!
    private var toileSousPanneau: NSLayoutConstraint!
    private var panneauOuvert = false
    /// L'interprète vocal tourne dans la page (1.1.14).
    private var interpreteActif = false

    override func loadView() {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()          // la session persiste
        configuration.allowsInlineMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = [] // le klaxon du silence sonne sans clic
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        if #available(iOS 14.0, *) {
            configuration.defaultWebpagePreferences.allowsContentJavaScript = true
        }
        // Fixé avant toute navigation : Turnstile exige un agent stable.
        configuration.applicationNameForUserAgent = "Rapporteur/\(pont.version)"
        toile = WKWebView(frame: .zero, configuration: configuration)
        toile.navigationDelegate = self
        toile.uiDelegate = self
        toile.allowsBackForwardNavigationGestures = true
        toile.scrollView.contentInsetAdjustmentBehavior = .never
        toile.backgroundColor = UIColor(named: "Fond")
        toile.isOpaque = false
        pont.attacher(a: toile)
        pont.surOuvrirReunion = { [weak self] lien in self?.ouvrirReunion(lien) }
        pont.surFermerReunion = { [weak self] in self?.fermerReunion() }
        panneau.surFermer = { [weak self] in self?.fermerReunion() }
        // L'interprète et la réunion du panneau (1.1.13), comme sur Android : la salle
        // demande, le panneau exécute et rend le son ou le micro à la salle.
        pont.surSonReunion = { [weak self] capter, niveau in self?.panneau.capter(capter, niveau: niveau) }
        pont.surParoleReunion = { [weak self] parler, niveau in self?.panneau.parler(parler, niveau: niveau) }
        pont.surVoixReunion = { [weak self] morceau, taux in self?.panneau.voix(morceau, taux: taux) }
        // La réunion du panneau LUE pour le compte rendu (1.1.19) : la salle demande un
        // regard, puis l'image de l'écran qu'elle garde ; panneau fermé, il n'y a rien.
        pont.surRegarderReunion = { [weak self] jeton, suite in
            guard let self = self, self.panneauOuvert else { suite(nil); return }
            self.panneau.regarder(jeton: jeton, suite)
        }
        pont.surImageReunion = { [weak self] jeton in
            guard let self = self, self.panneauOuvert else { return nil }
            return self.panneau.image(jeton: jeton)
        }
        pont.surOublierPrise = { [weak self] in self?.panneau.oublierPrise() }
        panneau.surSon = { [weak self] morceau, taux in
            self?.pont.direReunion("rapporteurSonReunion", "recevoir", "'\(morceau)',\(taux)")
        }
        panneau.surMicro = { [weak self] morceau, taux in
            self?.pont.direReunion("rapporteurMicroReunion", "recevoir", "'\(morceau)',\(taux)")
        }
        panneau.surEtatPrise = { [weak self] morceau in
            self?.pont.direReunion("rapporteurMicroReunion", "etat", "'\(morceau)'")
        }
        panneau.surEtat = { [weak self] in self?.pousserEtatReunion() }
        pont.surInterprete = { [weak self] actif in self?.tenirEveille(interprete: actif) }

        // La salle occupe tout l'écran. Une réunion ouverte ici prend le haut,
        // comme sur Android, et la salle reste dessous, « Démarrer » à portée.
        let fond = UIView()
        fond.backgroundColor = UIColor(named: "Fond")
        for vue in [toile!, panneau] as [UIView] {
            vue.translatesAutoresizingMaskIntoConstraints = false
            fond.addSubview(vue)
        }
        panneau.isHidden = true
        toileEnHaut = toile.topAnchor.constraint(equalTo: fond.topAnchor)
        toileSousPanneau = toile.topAnchor.constraint(equalTo: panneau.bottomAnchor)
        NSLayoutConstraint.activate([
            panneau.topAnchor.constraint(equalTo: fond.topAnchor),
            panneau.leadingAnchor.constraint(equalTo: fond.leadingAnchor),
            panneau.trailingAnchor.constraint(equalTo: fond.trailingAnchor),
            panneau.heightAnchor.constraint(equalTo: fond.heightAnchor, multiplier: 0.58),
            toileEnHaut,
            toile.leadingAnchor.constraint(equalTo: fond.leadingAnchor),
            toile.trailingAnchor.constraint(equalTo: fond.trailingAnchor),
            toile.bottomAnchor.constraint(equalTo: fond.bottomAnchor),
        ])
        view = fond
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        chargerAccueil()
        #if DEBUG
        // Banc de la lecture de la réunion (EssaiLecture) : `-essaiLecture 1`, jamais dans une
        // construction publiée.
        if EssaiLecture.demande { EssaiLecture.lancer(dans: view) }
        #endif
    }

    /// Sur iPad, la fenêtre porte ses commandes (fermer, réduire, disposer) dans son coin du haut,
    /// PAR-DESSUS le contenu : construite avec le SDK iOS 27, l'application n'a plus de bandeau
    /// réservé, et la zone sûre ne compte pas ces commandes — elles recouvraient le logo de la page.
    /// On ajoute donc leur hauteur à la zone sûre du haut : la page (`env(safe-area-inset-top)`) et
    /// le panneau de réunion descendent sous elles. La mesure se prend sur la FENÊTRE, que nos
    /// propres marges ne déplacent pas : pas de boucle. Sur un iPhone, l'écart est nul.
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        guard #available(iOS 26.0, *), let fenetre = view.window else { return }
        let sousLesCommandes = fenetre.layoutGuide(for: .safeArea(cornerAdaptation: .vertical)).layoutFrame.minY
        let ecart = max(0, sousLesCommandes - fenetre.safeAreaInsets.top)
        if abs(additionalSafeAreaInsets.top - ecart) > 0.5 {
            additionalSafeAreaInsets.top = ecart
        }
    }

    override var preferredStatusBarStyle: UIStatusBarStyle { panneauOuvert ? .lightContent : .default }

    // MARK: - La réunion tenue sur ce téléphone, DANS l'application

    /// Appelé par le pont : la salle demande d'ouvrir la réunion ici.
    private func ouvrirReunion(_ lien: URL) {
        guard let ici = toile.url, ici.scheme == "https",
              Self.hotes.contains(ici.host?.lowercased() ?? "") else { return }
        panneau.ouvrir(lien, langue: langueDeLaSalle(ici))
        guard !panneauOuvert else { return }
        panneauOuvert = true
        panneau.isHidden = false
        toileEnHaut.isActive = false
        toileSousPanneau.isActive = true
        // Écran éteint, iOS coupe le micro d'une page web : la réunion
        // n'entendrait plus le client. L'écran reste donc allumé.
        garderEcranAllume()
        setNeedsStatusBarAppearanceUpdate()
        UIView.animate(withDuration: 0.25) { self.view.layoutIfNeeded() }
    }

    private func fermerReunion() {
        guard panneauOuvert else { return }
        panneauOuvert = false
        // Plus de réunion : l'interprète qui l'écoutait ou y parlait est prévenu.
        if panneau.priseReunion { pont.direReunion("rapporteurSonReunion", "arrete") }
        if panneau.paroleReunion { pont.direReunion("rapporteurMicroReunion", "arrete") }
        panneau.vider()
        pousserEtatReunion()
        toileSousPanneau.isActive = false
        toileEnHaut.isActive = true
        panneau.isHidden = true
        garderEcranAllume()
        setNeedsStatusBarAppearanceUpdate()
        UIView.animate(withDuration: 0.25) { self.view.layoutIfNeeded() }
    }

    /// L'écran reste allumé tant qu'une page en a besoin : la réunion du panneau ou l'interprète.
    private func garderEcranAllume() {
        UIApplication.shared.isIdleTimerDisabled = panneauOuvert || interpreteActif
    }

    /// L'interprète vocal démarre ou s'arrête (1.1.14) — essai de Felly du 17/10/2026 : il se
    /// taisait dès que l'écran se verrouillait. L'écran reste donc allumé tant qu'il tourne ; et
    /// si le client le verrouille lui-même, la page n'est pas suspendue tant que l'application
    /// tourne (son micro, avec des écouteurs, ou l'enregistrement) : l'interprète peut continuer.
    private func tenirEveille(interprete actif: Bool) {
        interpreteActif = actif
        garderEcranAllume()
        if #available(iOS 17.0, *) {
            toile.configuration.preferences.inactiveSchedulingPolicy = actif ? WKPreferences.InactiveSchedulingPolicy.none : .suspend
        }
    }

    /// La salle doit savoir, sans attendre, si l'interprète peut se brancher sur la
    /// réunion du panneau (ouverte, sur un service connu).
    private func pousserEtatReunion() {
        pont.etatReunion(possible: panneauOuvert && panneau.possible)
    }

    private func langueDeLaSalle(_ url: URL) -> String {
        let premier = url.path.split(separator: "/").first.map(String.init) ?? ""
        return ["en", "pt", "es"].contains(premier) ? premier : "fr"
    }

    private func chargerAccueil(anglais: Bool = false) {
        toile.load(URLRequest(url: Self.site.appendingPathComponent(anglais ? "en/mobile" : "mobile")))
    }

    // MARK: - Compatibilité avec les anciens liens de connexion

    func traiterLien(_ lien: URL) {
        guard lien.scheme == "rapporteur", lien.host == "connexion" else { return }
        toile.load(URLRequest(url: Self.site.appendingPathComponent("connexion")))
    }

    // MARK: - Où la vue web a le droit d'aller

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = action.request.url else { decisionHandler(.cancel); return }
        let destination = PolitiqueNavigation.destination(url,
            cadrePrincipal: action.targetFrame?.isMainFrame,
            sourcePrincipale: action.sourceFrame.isMainFrame,
            clic: action.navigationType == .linkActivated)
        switch destination {
        case .permettre: decisionHandler(.allow); return
        case .refuser: break
        case .externe: UIApplication.shared.open(url)
        case .charger: webView.load(action.request)
        case .accueil(let anglais): chargerAccueil(anglais: anglais)
        case .connexion(let anglais):
            var composants = URLComponents(url: Self.site.appendingPathComponent(anglais ? "en/connexion" : "connexion"),
                                           resolvingAgainstBaseURL: false)!
            composants.queryItems = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.filter { $0.name == "retour" }
            if let connexion = composants.url { webView.load(URLRequest(url: connexion)) }
        case .retourConnexion: traiterLien(url)
        }
        decisionHandler(.cancel)
    }

    // MARK: - Hors connexion

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        // Une autre page : l'interprète de la précédente n'est plus là pour se dire arrêté.
        if interpreteActif { tenirEveille(interprete: false) }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        // Une page neuve de la salle : l'état de la réunion du panneau lui est redit,
        // et celui des écouteurs (1.1.13).
        pousserEtatReunion()
        pont.pousserEcouteurs()
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        montrerHorsLigneSiBesoin(error)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        montrerHorsLigneSiBesoin(error)
    }

    private func montrerHorsLigneSiBesoin(_ error: Error) {
        let e = error as NSError
        // -999 : navigation annulée (une autre a pris sa place) — pas une panne.
        guard e.domain == NSURLErrorDomain, e.code != NSURLErrorCancelled else { return }
        // Une séance en cours ne doit pas être remplacée par l'écran hors ligne.
        guard !pont.captureEnCours else { return }
        if let page = Bundle.main.url(forResource: "hors-ligne", withExtension: "html") {
            toile.loadFileURL(page, allowingReadAccessTo: page.deletingLastPathComponent())
        }
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        if interpreteActif { tenirEveille(interprete: false) }
        // Le moteur est mort (mémoire, mise à jour) : plutôt qu'un écran
        // blanc « qui ne s'ouvre plus », on recharge.
        if pont.captureEnCours { webView.reload() } else { chargerAccueil() }
    }

    // MARK: - Ce que la page demande à l'utilisateur

    /// Le micro d'une page : notre site seulement. La capture est native, la
    /// page ne devrait plus le demander — si elle le fait, elle l'obtient.
    @available(iOS 15.0, *)
    func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin,
                 initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType,
                 decisionHandler: @escaping (WKPermissionDecision) -> Void) {
        let notre = origin.protocol == "https" && [0, 443].contains(origin.port)
            && frame.isMainFrame && Self.hotes.contains(origin.host.lowercased())
        decisionHandler(notre && type == .microphone ? .grant : .deny)
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        let alerte = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        alerte.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler() })
        present(alerte, animated: true)
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        let alerte = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        alerte.addAction(UIAlertAction(title: NSLocalizedString("Annuler", comment: ""), style: .cancel) { _ in completionHandler(false) })
        alerte.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler(true) })
        present(alerte, animated: true)
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        // Toute navigation, y compris target=_blank, est traitée par la même
        // politique. Aucun second chemin ne peut ouvrir Safari depuis un cadre.
        return nil
    }
}
